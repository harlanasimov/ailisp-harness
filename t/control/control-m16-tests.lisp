(in-package #:ailh-tests)

(in-suite :ailh-control-m16)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-bsd-sockets))

(defun m16-provider-context (provider)
  (let ((context (make-effect-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(defun m16-make-host (&key (provider (make-fake-provider :id :fake :responses '("ok")))
                           (context nil)
                           (backend (make-memory-session-backend))
                           (plane (make-control-plane))
                           (event-limit 1024)
                           (auth-token "secret"))
  (make-standalone-control-host :plane plane
                     :session-backend backend
                     :context (or context (m16-provider-context provider))
                     :agent-factory (make-test-control-agent-factory)
                     :event-limit event-limit
                     :auth-token auth-token))

(defun m16-dispatch (host method params &key (token "secret") (id "req") (version 1))
  (control-host-dispatch
   host
   (make-control-request method :params params :token token :id id :version version)))

(test m16-protocol-auth-envelopes-and-capabilities
  (let* ((host (m16-make-host))
         (capabilities (control-host-capabilities host)))
    (is (= +control-protocol-version+ (getf capabilities :protocol-version)))
    (is (member :snapshot (getf capabilities :methods)))
    (is (member :approval/decide (getf capabilities :methods)))
    (is (eq t (getf capabilities :auth-required-p)))
    (let* ((response (m16-dispatch host :ping nil :id "p1"))
           (result (getf response :result)))
      (is (eq t (getf response :ok)))
      (is (string= "p1" (getf response :id)))
      (is (eq t (getf result :pong)))
      (is (= 1 (getf result :protocol-version))))
    (let ((missing (m16-dispatch host :ping nil :token nil :id "p2"))
          (wrong (m16-dispatch host :ping nil :token "wrong" :id "p3")))
      (is (null (getf missing :ok)))
      (is (eq :unauthorized (getf (getf missing :error) :code)))
      (is (null (getf wrong :ok)))
      (is (eq :unauthorized (getf (getf wrong :error) :code))))
    (let ((unsupported (m16-dispatch host :ping nil :version 99))
          (unknown (m16-dispatch host :does-not-exist nil))
          (invalid (control-host-dispatch host '(:ailisp-harness-control t :version 1))))
      (is (eq :unsupported-version (getf (getf unsupported :error) :code)))
      (is (eq :unknown-method (getf (getf unknown :error) :code)))
      (is (eq :invalid-request (getf (getf invalid :error) :code))))
    (let* ((request (make-control-request :follow :params '(:after 0 :limit 2)
                                          :token "secret" :id "wire-1"))
           (encoded (encode-control-message request))
           (decoded (decode-control-message encoded)))
      (is (equal request decoded))
      (signals invalid-control-message
        (decode-control-message "#.(error \"no\")"))
      (signals invalid-control-message
        (decode-control-message "(:a 1) (:b 2)"))
      (signals invalid-control-message
        (decode-control-message "(:a #:foo)"))
      (signals invalid-control-message
        (encode-control-message (list :x (make-hash-table)))))
    (let* ((snapshot (control-host-snapshot host)))
      (is (= +control-protocol-version+ (getf snapshot :protocol-version)))
      (is (integerp (getf snapshot :cursor)))
      (is (eq t (getf (getf snapshot :capabilities) :auth-required-p)))
      (is (listp (getf snapshot :sessions)))
      (is (listp (getf snapshot :approvals)))
      (is (listp (getf snapshot :questions))))
    (let* ((response (m16-dispatch host :capabilities nil))
           (result (getf response :result)))
      (is (eq t (getf response :ok)))
      (is (member :cursor-follow (getf result :features))))
    (let ((response (control-error-response "e1" :failed "boom")))
      (signals invalid-control-request
        (control-host-result response)))))

(test m16-event-cursor-reconnect-ordering-and-backpressure
  (let* ((host (m16-make-host :event-limit 4)))
    (dolist (id '("s1" "s2" "s3"))
      (control-host-session-create host :id id))
    (is (= 3 (control-host-current-cursor host)))
    (let* ((first (control-host-follow host :after 0 :limit 2))
           (second (control-host-follow host :after 0 :limit 2))
           (cursor (getf first :cursor)))
      (is (= 2 (length (getf first :events))))
      (is (equal (getf first :events) (getf second :events)))
      (is (eq t (getf first :more-p)))
      (is (= 2 cursor))
      (is (equal (list 1 2)
                 (mapcar (lambda (event) (getf event :sequence))
                         (getf first :events))))
      (let* ((resumed (control-host-follow host :after cursor :limit 10))
             (resumed-events (getf resumed :events)))
        (is (= 1 (length resumed-events)))
        (is (= 3 (getf (first resumed-events) :sequence)))
        (is (= 3 (getf resumed :cursor)))
        (is (null (getf resumed :more-p)))
        (let ((empty (control-host-follow host :after (getf resumed :cursor)
                                          :limit 10)))
          (is (null (getf empty :events)))
          (is (= 3 (getf empty :cursor)))))
      (let* ((subscription (control-host-subscribe host :after 1 :limit 2))
             (polled (control-subscription-poll subscription)))
        (is (= 2 (getf (first (getf polled :events)) :sequence)))
        (is (= 3 (control-subscription-cursor subscription)))
        (control-subscription-close subscription)
        (signals invalid-control-request (control-subscription-poll subscription))))
    (control-host-session-create host :id "s4")
    (control-host-session-create host :id "s5")
    (is (= 5 (control-host-current-cursor host)))
    (let ((response (m16-dispatch host :follow '(:after 0) :id "stale")))
      (is (null (getf response :ok)))
      (is (eq :resync-required (getf (getf response :error) :code))))
    (let ((retained (control-host-follow host :after 1 :limit 2)))
      (is (= 2 (getf (first (getf retained :events)) :sequence)))
      (is (= 3 (getf retained :cursor)))
      (is (eq t (getf retained :more-p))))
    (signals invalid-control-cursor (control-host-follow host :after 99))
    (signals invalid-control-request (control-host-follow host :after 0 :limit 0))
    (signals invalid-control-request (control-host-follow host :after 0 :limit 999))
    (let* ((snapshot (control-host-snapshot host))
           (cursor (getf snapshot :cursor))
           (response (m16-dispatch host :follow (list :after cursor) :id "from-snapshot")))
      (is (= 5 cursor))
      (is (eq t (getf response :ok)))
      (is (null (getf (getf response :result) :events))))))

(test m16-session-lifecycle-and-agent-bound-session
  (let* ((provider (make-fake-provider :id :fake :responses '("hello answer")))
         (context (m16-provider-context provider))
         (backend (make-memory-session-backend))
         (host (m16-make-host :provider provider :context context :backend backend)))
    (let ((summary (control-host-session-create host :id "s1"
                                                 :metadata '(:owner "team"))))
      (is (string= "s1" (getf summary :id)))
      (is (equal '(:owner "team") (getf summary :metadata)))
      (is (= 0 (getf summary :event-count))))
    (let ((duplicate (m16-dispatch host :session/create '(:id "s1"))))
      (is (null (getf duplicate :ok)))
      (is (eq :invalid-request (getf (getf duplicate :error) :code))))
    (is (= 1 (length (control-host-session-summaries host))))
    (is (= 1 (length (control-host-session-query host :metadata '(:owner "team")))))
    (is (null (control-host-session-query host :metadata '(:owner "other"))))
    (let ((created (m16-dispatch
                    host :agent/create
                    (list :id "agent1"
                          :provider-id :fake
                          :model "test-model"
                          :session-id "s1"
                          :system-prompt "be brief")
                    :id "create-agent")))
      (is (eq t (getf created :ok)))
      (is (eq :fake (getf (getf created :result) :provider-id)))
      (is (string= "test-model" (getf (getf created :result) :model))))
    (let* ((response (m16-dispatch
                      host :agent/prompt
                      '(:agent-id "agent1" :prompt "hi" :wait t)
                      :id "prompt"))
           (result (getf response :result)))
      (is (eq t (getf response :ok)))
      (is (eq :completed (getf result :status)))
      (is (string= "hello answer" (getf result :final-message)))
      (is (= 1 (getf result :turns))))
    (let* ((detail (control-host-session-detail host "s1"))
           (messages (getf detail :messages))
           (steps (getf detail :steps)))
      (is (equal '(:system :user :assistant)
                 (mapcar (lambda (message) (getf message :role)) messages)))
      (is (= 1 (length steps)))
      (is (eq :model-call (getf (first steps) :kind)))
      (is (listp (getf detail :tool-usage)))
      (is (listp (getf detail :token-usage)))
      (is (listp (getf detail :compaction-state))))
    (let ((resumed (control-host-session-resume host "s1")))
      (is (eq t (getf resumed :resumed-p)))
      (is (string= "s1" (getf resumed :id)))
      (is (plusp (getf resumed :event-count))))
    (let* ((events (getf (control-host-follow host :after 0 :limit 100) :events))
           (types (mapcar (lambda (event) (getf event :type)) events)))
      (is (member :session.created types))
      (is (member :agent.registered types))
      (is (member :run.started types))
      (is (member :run.finished types)))
    (let ((again (m16-dispatch host :agent/prompt
                               '(:agent-id "agent1" :prompt "again" :wait t)
                               :id "prompt-2")))
      (is (eq t (getf again :ok)))
      (is (eq :completed (getf (getf again :result) :status))))
    (control-host-unregister-agent host "agent1")
    (let ((deleted (m16-dispatch host :session/delete '(:id "s1"))))
      (is (eq t (getf deleted :ok)))
      (is (eq t (getf (getf deleted :result) :deleted-p))))
    (let ((missing (m16-dispatch host :session/get '(:id "s1"))))
      (is (null (getf missing :ok)))
      (is (eq :not-found (getf (getf missing :error) :code))))))

(test m16-agent-controls-steer-followup-and-cancel
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses (list '(:content "first" :delay 0.2)
                                     "second")))
         (host (m16-make-host :provider provider)))
    (let* ((created (control-host-create-agent host
                                               :id :steer-agent
                                               :provider-id :fake
                                               :model "test-model"
                                               :session-id "steer-session"))
           (run (control-host-start-agent-prompt host :steer-agent "start")))
      (declare (ignore created))
      (is (eq :running (getf run :status)))
      (let ((steered (m16-dispatch host :agent/steer
                                   '(:agent-id :steer-agent :message "steer me")))
            (followed (m16-dispatch host :agent/followup
                                    '(:agent-id :steer-agent :message "follow up"))))
        (is (eq t (getf (getf steered :result) :queued-p)))
        (is (eq t (getf (getf followed :result) :queued-p))))
      (let ((finished (control-host-wait-for-run
                       host (getf run :run-id) :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "second" (getf finished :final-message)))
        (is (= 2 (getf finished :turns))))
      (let* ((calls (fake-provider-calls provider))
             (all-messages
               (loop for call in calls
                     for request = (getf call :request)
                     append (mapcar #'message-content
                                    (completion-request-messages request)))))
        (is (= 2 (length calls)))
        (is (member "steer me" all-messages :test #'string=))
        (is (member "follow up" all-messages :test #'string=)))
      (let* ((events (getf (control-host-follow host :after 0 :limit 100) :events))
             (types (mapcar (lambda (event) (getf event :type)) events)))
        (is (member :agent.steer types))
        (is (member :agent.followup types))))
    (let* ((slow-provider (make-fake-provider
                           :id :slow
                           :responses (list '(:content "slow" :delay 0.3))))
           (cancel-host (m16-make-host :provider slow-provider)))
      (control-host-create-agent cancel-host
                                 :id :slow-agent
                                 :provider-id :slow
                                 :model "test-model"
                                 :session-id "slow-session")
      (let* ((run (control-host-start-agent-prompt cancel-host :slow-agent "wait"))
             (run-id (getf run :run-id)))
        (sleep 0.03)
        (let ((cancelled (m16-dispatch cancel-host :agent/cancel
                                       '(:agent-id :slow-agent :reason "stop"))))
          (is (eq t (getf (getf cancelled :result) :cancelled-p)))
          (is (string= "stop" (getf (getf cancelled :result) :reason))))
        (let ((finished (control-host-wait-for-run cancel-host run-id :timeout 3)))
          (is (eq :cancelled (getf finished :status)))
          (is (eq :cancelled (getf finished :stop-reason))))
        (let* ((events (getf (control-host-follow cancel-host
                                                  :after 0 :limit 100)
                             :events))
               (types (mapcar (lambda (event) (getf event :type)) events)))
          (is (member :run.cancel-requested types))
          (is (member :run.finished types)))))))

(test m16-approval-and-question-roundtrip
  (let* ((approval-provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "call-1"
                               :name :secure
                               :arguments '(:text "hi"))))
                  "done")))
         (context (m16-provider-context approval-provider))
         (registry (make-tool-registry))
         (executed (list :not-run))
         (executor (make-standalone-tool-executor
                    :handlers (list :secure
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (setf (car executed) (getf arguments :text))
                                      (format nil "secure:~A" (getf arguments :text))))
                    :permissions (list (make-tool-permission
                                        :tool-id :secure
                                        :requires-approval-p t))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :tool-registry registry
                            :tool-executor executor))
         (host (m16-make-host :provider approval-provider :context context)))
    (tool-registry-register
     registry
     (make-tool-definition
      :id :secure
      :description "Secure echo."
      :parameters (list (make-tool-parameter :name :text
                                             :type 'string
                                             :required-p t))))
    (control-host-register-agent host "secure-agent" agent)
    (let* ((start (control-host-start-agent-prompt host "secure-agent" "run secure"))
           (run-id (getf start :run-id))
           (pending nil))
      (loop repeat 400
            do (setf pending (control-host-approvals host :pending-only t))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (let ((request (first pending)))
        (is (eq :pending (getf request :status)))
        (is (eq :secure (getf request :tool-id)))
        (is (string= "call-1" (getf request :tool-call-id)))
        (is (equal '(:text "hi") (getf request :arguments)))
        (is (stringp (getf request :correlation-id)))
        (is (eq :not-run (car executed)))
        (let ((decided (m16-dispatch
                        host :approval/decide
                        (list :request-id (getf request :request-id)
                              :approved t
                              :reason "approved in test"))))
          (is (eq t (getf decided :ok)))
          (is (eq :approved (getf (getf decided :result) :status)))))
      (let ((finished (control-host-wait-for-run host run-id :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "done" (getf finished :final-message))))
      (is (string= "hi" (car executed)))
      (let* ((events (getf (control-host-follow host :after 0 :limit 100) :events))
             (types (mapcar (lambda (event) (getf event :type)) events)))
        (is (member :approval.requested types))
        (is (member :approval.decided types))
        (is (member :run.finished types))))
    (let ((duplicate (m16-dispatch
                      host :approval/decide
                      '(:request-id "approval-1" :approved nil))))
      (is (eq :approval-already-decided
              (getf (getf duplicate :error) :code))))
    (let ((unknown (m16-dispatch
                    host :approval/decide
                    '(:request-id "missing" :approved t))))
      (is (eq :unknown-approval (getf (getf unknown :error) :code))))
    (let ((question (control-host-ask-question
                     host "Choose?" :options '("a" "b")
                     :context '(:kind :choice))))
      (is (eq :pending (getf question :status)))
      (let ((id (getf question :request-id)))
        (is (= 1 (length (control-host-questions host :pending-only t))))
        (let ((answered (control-host-answer-question host id "a")))
          (is (eq :answered (getf answered :status)))
          (is (string= "a" (getf answered :answer))))
        (is (string= "a" (control-host-wait-for-question host id :timeout 1)))
        (let ((duplicate (m16-dispatch
                          host :question/answer
                          (list :request-id id :answer "b"))))
          (is (eq :question-already-answered
                  (getf (getf duplicate :error) :code))))))))

(test m16-scoped-approval-provider-isolation-across-agents-and-hosts
  (let* ((executed '())
         (original-approval-hook
           (make-function-approval-hook
            (lambda (request)
              (declare (ignore request))
              nil)))
         (executor (make-standalone-tool-executor
                    :approval-hook original-approval-hook
                    :handlers
                    (list :secure
                          (lambda (arguments execution-context)
                            (declare (ignore execution-context))
                            (push (getf arguments :text) executed)
                            (format nil "secure:~A" (getf arguments :text))))
                    :permissions
                    (list (make-tool-permission
                           :tool-id :secure
                           :requires-approval-p t))))
         (definition
           (make-tool-definition
            :id :secure
            :description "Secure echo."
            :parameters
            (list (make-tool-parameter :name :text :type 'string
                                       :required-p t))))
         (registry-a (make-tool-registry :definitions (list definition)))
         (registry-b (make-tool-registry :definitions (list definition)))
         (provider-a
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "call-a" :name :secure
                               :arguments '(:text "a"))))
                  "done-a")))
         (provider-b
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "call-b" :name :secure
                               :arguments '(:text "b"))))
                  "done-b")))
         (context-a (m16-provider-context provider-a))
         (context-b (m16-provider-context provider-b))
         (agent-a (make-standalone-agent
                   :context context-a :provider-id :fake :model "test-model"
                   :tool-registry registry-a :tool-executor executor))
         (agent-b (make-standalone-agent
                   :context context-b :provider-id :fake :model "test-model"
                   :tool-registry registry-b :tool-executor executor))
         (host-a (m16-make-host :provider provider-a :context context-a))
         (host-b (m16-make-host :provider provider-b :context context-b)))
    (control-host-register-agent host-a "agent-a" agent-a)
    (control-host-register-agent host-b "agent-b" agent-b)
    (is (eq original-approval-hook
            (tool-executor-approval-hook executor)))
    (is (null (tool-executor-question-hook executor)))
    (let* ((scope-a (agent-scope agent-a))
           (scope-b (agent-scope agent-b))
           (provider-service-a
             (and scope-a
                  (context-resolve-service (scope-context scope-a)
                                           :tool-approval-provider)))
           (provider-service-b
             (and scope-b
                  (context-resolve-service (scope-context scope-b)
                                           :tool-approval-provider))))
      (is (not (eq scope-a scope-b)))
      (is (typep provider-service-a 'control-approval-hook))
      (is (typep provider-service-b 'control-approval-hook))
      (is (not (eq provider-service-a provider-service-b))))
    (let* ((start (control-host-start-agent-prompt host-a "agent-a" "run a"))
           (run-id (getf start :run-id))
           (pending nil))
      (loop repeat 400
            do (setf pending (control-host-approvals host-a :pending-only t))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (is (null (control-host-approvals host-b)))
      (let ((request-id (getf (first pending) :request-id)))
        (let ((decided
                (m16-dispatch host-a :approval/decide
                              (list :request-id request-id
                                    :approved t :reason "host-a approved"))))
          (is (eq t (getf decided :ok)))))
      (let ((finished (control-host-wait-for-run host-a run-id :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "done-a" (getf finished :final-message))))
      (is (equal '("a") executed)))
    (let* ((start (control-host-start-agent-prompt host-b "agent-b" "run b"))
           (run-id (getf start :run-id))
           (pending nil))
      (loop repeat 400
            do (setf pending (control-host-approvals host-b :pending-only t))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (is (null (control-host-approvals host-a :pending-only t)))
      (let ((request-id (getf (first pending) :request-id)))
        (let ((decided
                (m16-dispatch host-b :approval/decide
                              (list :request-id request-id
                                    :approved t :reason "host-b approved"))))
          (is (eq t (getf decided :ok)))))
      (let ((finished (control-host-wait-for-run host-b run-id :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "done-b" (getf finished :final-message))))
      (is (equal '("b" "a") executed)))))

(test m16-scoped-question-provider-isolation-across-agents-and-hosts
  (let* ((answers '())
         (original-question-hook
           (make-function-question-hook
            (lambda (request)
              (declare (ignore request))
              "original")))
         (executor (make-standalone-tool-executor
                    :question-hook original-question-hook
                    :handlers
                    (list :ask
                          (lambda (arguments execution-context)
                            (let* ((hook (tool-execution-context-question-hook
                                          execution-context))
                                   (request
                                     (make-question-request
                                      :definition
                                      (tool-execution-context-definition
                                       execution-context)
                                      :permission
                                      (tool-execution-context-permission
                                       execution-context)
                                      :arguments arguments
                                      :prompt (getf arguments :prompt)
                                      :execution-context execution-context))
                                   (answer (request-user-question hook request)))
                              (push answer answers)
                              answer)))
                    :permissions
                    (list (make-tool-permission
                           :tool-id :ask
                           :requires-approval-p nil))))
         (definition
           (make-tool-definition
            :id :ask
            :description "Ask user."
            :parameters
            (list (make-tool-parameter :name :prompt :type 'string
                                       :required-p t))))
         (registry-a (make-tool-registry :definitions (list definition)))
         (registry-b (make-tool-registry :definitions (list definition)))
         (provider-a
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "ask-a" :name :ask
                               :arguments '(:prompt "A?"))))
                  "done-ask-a")))
         (provider-b
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "ask-b" :name :ask
                               :arguments '(:prompt "B?"))))
                  "done-ask-b")))
         (context-a (m16-provider-context provider-a))
         (context-b (m16-provider-context provider-b))
         (agent-a (make-standalone-agent
                   :context context-a :provider-id :fake :model "test-model"
                   :tool-registry registry-a :tool-executor executor))
         (agent-b (make-standalone-agent
                   :context context-b :provider-id :fake :model "test-model"
                   :tool-registry registry-b :tool-executor executor))
         (host-a (m16-make-host :provider provider-a :context context-a))
         (host-b (m16-make-host :provider provider-b :context context-b)))
    (control-host-register-agent host-a "agent-a" agent-a)
    (control-host-register-agent host-b "agent-b" agent-b)
    (is (eq original-question-hook
            (tool-executor-question-hook executor)))
    (let* ((scope-a (agent-scope agent-a))
           (scope-b (agent-scope agent-b))
           (provider-service-a
             (and scope-a
                  (context-resolve-service (scope-context scope-a)
                                           :question-provider)))
           (provider-service-b
             (and scope-b
                  (context-resolve-service (scope-context scope-b)
                                           :question-provider))))
      (is (typep provider-service-a 'control-question-hook))
      (is (typep provider-service-b 'control-question-hook))
      (is (not (eq provider-service-a provider-service-b))))
    (let* ((start (control-host-start-agent-prompt host-a "agent-a" "ask a"))
           (run-id (getf start :run-id))
           (pending nil))
      (loop repeat 400
            do (setf pending (control-host-questions host-a :pending-only t))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (is (null (control-host-questions host-b)))
      (let ((request-id (getf (first pending) :request-id)))
        (is (eq :answered
                (getf (control-host-answer-question host-a request-id "alice")
                      :status))))
      (let ((finished (control-host-wait-for-run host-a run-id :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "done-ask-a" (getf finished :final-message))))
      (is (equal '("alice") answers)))
    (let* ((start (control-host-start-agent-prompt host-b "agent-b" "ask b"))
           (run-id (getf start :run-id))
           (pending nil))
      (loop repeat 400
            do (setf pending (control-host-questions host-b :pending-only t))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (is (null (control-host-questions host-a :pending-only t)))
      (let ((request-id (getf (first pending) :request-id)))
        (is (eq :answered
                (getf (control-host-answer-question host-b request-id "bob")
                      :status))))
      (let ((finished (control-host-wait-for-run host-b run-id :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "done-ask-b" (getf finished :final-message))))
      (is (equal '("bob" "alice") answers)))))

(test m16-stdio-and-socket-transports-with-local-auth
  (let* ((host (m16-make-host))
         (ping (encode-control-message
                (make-control-request :ping :token "secret" :id "stdin-1")))
         (bad (encode-control-message
               (make-control-request :ping :token "wrong" :id "stdin-2")))
         (input (make-string-input-stream
                 (format nil "~A~%~A~%not a plist~%" ping bad)))
         (output (make-string-output-stream)))
    (control-serve-stream host :input input :output output)
    (let* ((text (get-output-stream-string output))
           (lines (with-input-from-string (stream text)
                    (loop for line = (read-line stream nil :eof)
                          while (not (eq line :eof))
                          collect line))))
      (is (= 3 (length lines)))
      (let ((response (decode-control-message (first lines))))
        (is (eq t (getf response :ok)))
        (is (string= "stdin-1" (getf response :id))))
      (let ((response (decode-control-message (second lines))))
        (is (null (getf response :ok)))
        (is (eq :unauthorized (getf (getf response :error) :code))))
      (let ((response (decode-control-message (third lines))))
        (is (null (getf response :ok)))
        (is (eq :invalid-request (getf (getf response :error) :code))))))
  #+sbcl
  (let* ((host (m16-make-host))
         (server (start-control-socket-server host)))
    (unwind-protect
         (progn
           (is (control-socket-server-running-p server))
           (let* ((port (control-socket-server-port server))
                  (socket (make-instance 'sb-bsd-sockets:inet-socket
                                         :type :stream
                                         :protocol :tcp)))
             (unwind-protect
                  (progn
                    (sb-bsd-sockets:socket-connect socket #(127 0 0 1) port)
                    (let ((stream (sb-bsd-sockets:socket-make-stream
                                   socket :input t :output t
                                   :buffering :none :external-format :utf-8)))
                      (unwind-protect
                           (progn
                             (control-write-message
                              stream
                              (make-control-request :snapshot :token "secret"
                                                    :id "sock-1"))
                             (let ((response (control-read-message stream)))
                               (is (eq t (getf response :ok)))
                               (is (= +control-protocol-version+
                                      (getf (getf response :result)
                                            :protocol-version))))
                             (control-write-message
                              stream
                              (make-control-request :ping :token "bad"
                                                    :id "sock-2"))
                             (let ((response (control-read-message stream)))
                               (is (null (getf response :ok)))
                               (is (eq :unauthorized
                                       (getf (getf response :error) :code)))))
                        (ignore-errors (close stream)))))
               (ignore-errors (sb-bsd-sockets:socket-close socket)))))
      (stop-control-socket-server server))
    (is (not (control-socket-server-running-p server)))))

(test m16-approval-denial-blocks-tool-handler
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "call-denied"
                               :name :secure
                               :arguments '(:text "nope"))))
                  "denied-done")))
         (context (m16-provider-context provider))
         (registry (make-tool-registry))
         (executed (list :not-run))
         (executor (make-standalone-tool-executor
                    :handlers (list :secure
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (setf (car executed) (getf arguments :text))
                                      "should-not-run"))
                    :permissions (list (make-tool-permission
                                        :tool-id :secure
                                        :requires-approval-p t))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :tool-registry registry
                            :tool-executor executor))
         (host (m16-make-host :provider provider :context context)))
    (tool-registry-register
     registry
     (make-tool-definition
      :id :secure
      :description "Secure echo."
      :parameters (list (make-tool-parameter :name :text
                                             :type 'string
                                             :required-p t))))
    (control-host-register-agent host "deny-agent" agent)
    (let* ((start (control-host-start-agent-prompt host "deny-agent" "run"))
           (run-id (getf start :run-id))
           (pending nil))
      (loop repeat 400
            do (setf pending (control-host-approvals host :pending-only t))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (let* ((request-id (getf (first pending) :request-id))
             (decided (m16-dispatch
                       host :approval/decide
                       (list :request-id request-id
                             :approved nil
                             :reason "denied in test"))))
        (is (eq t (getf decided :ok)))
        (is (eq :denied (getf (getf decided :result) :status)))
        (is (null (getf (getf decided :result) :approved-p))))
      (let ((finished (control-host-wait-for-run host run-id :timeout 3)))
        (is (eq :completed (getf finished :status)))
        (is (string= "denied-done" (getf finished :final-message))))
      (is (eq :not-run (car executed)))
      (let* ((approvals (control-host-approvals host))
             (request (first approvals)))
        (is (eq :denied (getf request :status)))
        (is (string= "denied in test" (getf request :reason))))
      (let* ((events (getf (control-host-follow host :after 0 :limit 100)
                           :events))
             (decided-event
               (find-if (lambda (event)
                          (eq (getf event :type) :approval.decided))
                        events)))
        (is (not (null decided-event)))
        (is (null (getf (getf decided-event :data) :approved-p)))))))

(test m16-control-host-cancel-subagent-delegates-to-orchestration-runtime
  (let* ((provider (make-fake-provider
                    :id :echo
                    :responses (list '(:content "late" :delay 0.3))))
         (context (m16-provider-context provider))
         (manager (make-subagent-manager :max-active-subagents 2 :max-depth 1))
         (host (m16-make-host :context context)))
    (signals invalid-control-request
      (control-host-cancel-subagent host "missing"))
    (install-orchestration-runtime
     context
     (make-orchestration-runtime :context context
                                 :subagent-manager manager))
    (signals ailh-orchestration:unknown-managed-subagent
      (control-host-cancel-subagent host "missing"))
    (let* ((handle (subagent-manager-spawn
                    manager "cancel-me" "late"
                    (make-standalone-subagent :id :worker
                                   :provider-id :echo
                                   :model "echo-model")
                    :parent-context context))
           (result (control-host-cancel-subagent host "cancel-me"
                                                 :reason "stop")))
      (is (eq t (getf result :cancelled-p)))
      (is (null (getf result :interrupted-p)))
      (is (equal "cancel-me" (getf result :identifier)))
      (is (eq (getf result :status) (getf result :handle-status)))
      (is (member (getf result :status) '(:registered :running :cancelled)))
      (is (eq :cancelled
              (subagent-run-result-status (subagent-wait handle)))))))

(test m16-scope-without-registry-fails-closed-without-shared-executor-crosstalk
  (let* ((executed '())
         (original-approval-hook
           (make-function-approval-hook
            (lambda (request)
              (declare (ignore request))
              nil)))
         (original-question-hook
           (make-function-question-hook
            (lambda (request)
              (declare (ignore request))
              "original-question")))
         (executor
           (make-standalone-tool-executor
            :approval-hook original-approval-hook
            :question-hook original-question-hook
            :handlers
            (list :secure
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (push (getf arguments :text) executed)
                    (format nil "secure:~A" (getf arguments :text))))
            :permissions
            (list (make-tool-permission
                   :tool-id :secure
                   :requires-approval-p t))))
         (definition
           (make-tool-definition
            :id :secure
            :description "Secure echo."
            :parameters
            (list (make-tool-parameter :name :text :type 'string
                                       :required-p t))))
         (registry-a (make-tool-registry :definitions (list definition)))
         (registry-b (make-tool-registry :definitions (list definition)))
         (provider-a
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "call-a" :name :secure
                               :arguments '(:text "a"))))
                  "done-a")))
         (provider-b
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "call-b" :name :secure
                               :arguments '(:text "b"))))
                  "done-b")))
         (context-a (m16-provider-context provider-a))
         (context-b (m16-provider-context provider-b))
         (scope-a (make-scope :name :m16-no-registry-scope-a
                              :context context-a
                              :service-registry nil))
         (scope-b (make-scope :name :m16-no-registry-scope-b
                              :context context-b
                              :service-registry nil))
         (agent-a (make-standalone-agent
                   :context context-a :scope scope-a
                   :provider-id :fake :model "test-model"
                   :tool-registry registry-a :tool-executor executor))
         (agent-b (make-standalone-agent
                   :context context-b :scope scope-b
                   :provider-id :fake :model "test-model"
                   :tool-registry registry-b :tool-executor executor))
         (host-a (m16-make-host :provider provider-a :context context-a))
         (host-b (m16-make-host :provider provider-b :context context-b)))
    (is (null (scope-service-registry scope-a)))
    (is (null (scope-service-registry scope-b)))
    (signals invalid-control-request
      (control-host-register-agent host-a "agent-a" agent-a))
    (is (eq original-approval-hook
            (tool-executor-approval-hook executor)))
    (is (eq original-question-hook
            (tool-executor-question-hook executor)))
    (is (eq scope-a (agent-scope agent-a)))
    (is (null (getf (control-host-snapshot host-a) :agents)))
    (signals invalid-control-request
      (control-host-register-agent host-b "agent-b" agent-b))
    (is (eq original-approval-hook
            (tool-executor-approval-hook executor)))
    (is (eq original-question-hook
            (tool-executor-question-hook executor)))
    (is (eq scope-b (agent-scope agent-b)))
    (is (null (getf (control-host-snapshot host-b) :agents)))
    (dolist (scope (list scope-a scope-b))
      (multiple-value-bind (provider found-p)
          (context-resolve-service (scope-context scope)
                                   :tool-approval-provider)
        (declare (ignore provider))
        (is (not found-p)))
      (multiple-value-bind (provider found-p)
          (context-resolve-service (scope-context scope)
                                   :question-provider)
        (declare (ignore provider))
        (is (not found-p))))
    (is (null executed))))

(test m16-control-host-agent-scope-construction-helpers
  (let* ((provider (make-fake-provider :id :fake :responses '("ok")))
         (context (m16-provider-context provider))
         (original-approval-hook
           (make-function-approval-hook
            (lambda (request)
              (declare (ignore request))
              nil)))
         (original-question-hook
           (make-function-question-hook
            (lambda (request)
              (declare (ignore request))
              "original-question")))
         (executor
           (make-standalone-tool-executor
            :approval-hook original-approval-hook
            :question-hook original-question-hook))
         (host (m16-make-host :provider provider :context context)))
    (signals invalid-control-request
      (make-control-host-agent-scope))
    (let* ((scope (make-control-host-agent-scope
                   :context context :name :m16-explicit-agent-scope))
           (registry (scope-service-registry scope))
           (agent (make-standalone-agent
                   :context context :scope scope
                   :provider-id :fake :model "test-model"
                   :tool-executor executor)))
      (is (typep scope 'scope))
      (is (not (null registry)))
      (is (not (eq context (scope-context scope))))
      (is (eq scope (agent-scope agent)))
      (is (eq original-approval-hook
              (tool-executor-approval-hook executor)))
      (is (eq original-question-hook
              (tool-executor-question-hook executor)))
      (control-host-register-agent host "scoped-helper-agent" agent)
      (is (typep (context-resolve-service (scope-context scope)
                                          :tool-approval-provider)
                 'control-approval-hook))
      (is (typep (context-resolve-service (scope-context scope)
                                          :question-provider)
                 'control-question-hook))
      (is (eq original-approval-hook
              (tool-executor-approval-hook executor)))
      (is (eq original-question-hook
              (tool-executor-question-hook executor))))
    (let* ((scope-less-agent
             (make-standalone-agent
              :context context
              :provider-id :fake :model "test-model"
              :tool-executor executor))
           (initial-scope (agent-scope scope-less-agent))
           (attached (control-host-ensure-agent-scope scope-less-agent)))
      (is (null initial-scope))
      (is (typep attached 'scope))
      (is (not (null (scope-service-registry attached))))
      (is (eq attached (agent-scope scope-less-agent)))
      (is (ailh-agent-runtime:agent-owns-scope-p scope-less-agent))
      (is (eq attached (control-host-ensure-agent-scope scope-less-agent)))
      (control-host-register-agent host "scope-less-helper-agent" scope-less-agent)
      (is (typep (context-resolve-service (scope-context attached)
                                          :tool-approval-provider)
                 'control-approval-hook))
      (is (eq original-approval-hook
              (tool-executor-approval-hook executor)))
      (is (eq original-question-hook
              (tool-executor-question-hook executor))))
    (let* ((bare-scope (make-scope :name :m16-bare-scope-for-helper-test
                                   :context context
                                   :service-registry nil))
           (bare-agent (make-standalone-agent
                        :context context :scope bare-scope
                        :provider-id :fake :model "test-model"
                        :tool-executor executor)))
      (is (null (scope-service-registry bare-scope)))
      (signals invalid-control-request
        (control-host-ensure-agent-scope bare-agent))
      (is (eq bare-scope (agent-scope bare-agent)))
      (is (eq original-approval-hook
              (tool-executor-approval-hook executor)))
      (is (eq original-question-hook
              (tool-executor-question-hook executor))))))
