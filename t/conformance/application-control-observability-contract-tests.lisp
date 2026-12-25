(in-package #:ailh-tests)

(in-suite :ailh-application-control-observability-contract)

;;; R5-07 application/control/observability contract tests

(defun r507-provider-context (&rest providers)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (copy-list providers)))
    (install-default-model-gateway context)
    context))

(defun r507-request (service method params &key token)
  (ailh-services:application-service-request
   service method
   :params params
   :token (or token
              (ailh-services:application-service-auth-token service))))

(defun r507-query-params (method)
  (case method
    (:follow '(:after 0 :limit 32))
    (:session/get '(:id "r507-query-session"))
    (:session/projection '(:id "r507-query-session"
                           :include-messages nil
                           :include-trace nil))
    (:session/search '(:id "r507-query-session" :text "needle"))
    (:session/export '(:id "r507-query-session" :format :json))
    (:session/replay '(:id "r507-query-session"))
    (:agent/get '(:agent-id "r507-query-agent"))
    (:agent/context '(:agent-id "r507-query-agent"))
    (:inspect/store-session '(:session-id "r507-query-session"))
    (:inspect/agent-trace '(:agent-id "r507-query-agent"))
    (:orchestration/get '(:agent-id "r507-query-agent"))
    (otherwise '())))

(defun r507-json-attribute (attributes name)
  (let ((entry (find name attributes
                     :key (lambda (attribute)
                            (json-object-get attribute "key"))
                     :test #'string=)))
    (and entry
         (let ((value (json-object-get entry "value")))
           (or (json-object-get value "stringValue")
               (json-object-get value "intValue")
               (json-object-get value "boolValue"))))))

(test r507-profile-precedence-contract
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (base (merge-pathnames "base.sexp" directory))
           (profile (merge-pathnames "profile.sexp" directory))
           (patch1 (merge-pathnames "patch1.sexp" directory))
           (patch2 (merge-pathnames "patch2.sexp" directory))
           (bad-patch (merge-pathnames "bad-patch.sexp" directory))
           (unsafe (merge-pathnames "unsafe.sexp" directory)))
      (ensure-directories-exist workspace)
      (m24-write-file
       base
       (format nil "(:id \"base\" :workspace-root ~S :workspace-directory ~S :sandbox-mode :workspace-write :max-turns 6 :time-context (:enabled t :timezones (:utc)))~%"
               (namestring workspace) (namestring workspace)))
      (m24-write-file
       profile
       "(:id \"r507\" :extends \"base.sexp\" :composition :tui :max-turns 10 :time-context (:market-session-p nil))")
      (m24-write-file
       patch1
       "(:approval-policy :never :max-turns 20 :time-context (:enabled nil))")
      (m24-write-file
       patch2
       "(:max-turns 15 :allow-network-p t)")
      (let* ((composition (compose-profile :profile-path profile
                                           :patches (list patch1 patch2)
                                           :base-directory directory))
             (layers (profile-composition-layers composition))
             (effective (profile-composition-effective composition))
             (dump (profile-composition-dump composition)))
        (is (equal '(:defaults :composition :profile-parent-1 :profile
                     :patch-overlay-1 :patch-overlay-2)
                   (mapcar #'profile-layer-name layers)))
        (is (every (lambda (layer) (typep layer 'ailh-config:config-layer))
                   layers))
        (is (string= "r507" (getf effective :id)))
        (is (= 15 (getf effective :max-turns)))
        (is (eq :never (getf effective :approval-policy)))
        (is (eq :workspace-write (getf effective :sandbox-mode)))
        (is (getf effective :allow-network-p))
        (is (eq nil (getf (getf effective :time-context) :enabled)))
        (is (equal '(:utc) (getf (getf effective :time-context) :timezones)))
        (is (eq nil (getf (getf effective :time-context) :market-session-p)))
        (is (not (getf effective :composition)))
        (is (not (getf effective :extends)))
        (is (not (getf effective :patches)))
        (is (= 6 (length (getf dump :layers))))
        (is (string= "r507" (getf (getf dump :effective) :id)))
        (is (equal (list (namestring (truename patch1))
                         (namestring (truename patch2)))
                   (getf dump :patches))))
      (m24-write-file bad-patch "(:max-turns 0)")
      (handler-case
          (progn
            (compose-profile :profile-path profile
                             :patches (list bad-patch)
                             :base-directory directory)
            (fail "Expected an invalid patch to fail profile composition."))
        (invalid-management-profile (condition)
          (is (eq :patch
                  (ailh-management:invalid-management-profile-layer condition)))
          (is (eq :max-turns
                  (ailh-management:invalid-management-profile-key condition)))
          (is (string= (namestring (truename bad-patch))
                       (ailh-management:invalid-management-profile-source condition)))
          (let ((reason (ailh-management:management-error-reason condition)))
            (is (search "layer :PATCH" reason))
            (is (search "key :MAX-TURNS" reason))
            (is (search (namestring (truename bad-patch)) reason)))))
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (handler-case
          (progn
            (compose-profile :profile-path unsafe :base-directory directory)
            (fail "Expected an unsafe profile reader to fail."))
        (invalid-management-profile (condition)
          (is (eq :profile
                  (ailh-management:invalid-management-profile-layer condition)))
          (is (string= (namestring (truename unsafe))
                       (ailh-management:invalid-management-profile-source condition))))))))

(test r507-control-lifecycle-contract
  (let* ((token "r507-token")
         (provider (make-fake-provider :id :fake :responses '("contract answer")))
         (context (r507-provider-context provider))
         (plane (make-control-plane))
         (host (make-standalone-control-host :plane plane
                                  :session-backend (make-memory-session-backend)
                                  :context context
                                  :agent-factory (make-test-control-agent-factory)
                                  :auth-token token
                                  :event-limit 256))
         (service (ailh-services:ensure-application-service host)))
    (let ((capabilities (ailh-services:application-service-capabilities service)))
      (is (= +control-protocol-version+
             (getf capabilities :protocol-version)))
      (is (eq t (getf capabilities :auth-required-p)))
      (is (member :session/create (getf capabilities :methods)))
      (is (member :session/list (getf capabilities :methods)))
      (is (member :approval/decide (getf capabilities :methods)))
      (is (member :question/ask (getf capabilities :methods))))
    (let ((response (r507-request service :session/list '() :token "wrong")))
      (is (not (getf response :ok)))
      (is (eq :unauthorized (getf (getf response :error) :code))))
    (let ((response (r507-request service :session/create
                                  '(:id "r507-session"
                                    :metadata (:owner "contract")
                                    :title "Contract session"))))
      (is (getf response :ok))
      (is (string= "r507-session"
                   (getf (getf response :result) :id))))
    (let ((response (r507-request service :session/query
                                  '(:metadata (:owner "contract")))))
      (is (getf response :ok))
      (is (= 1 (length (getf response :result)))))
    (let ((response (r507-request service :agent/create
                                  (list :id "r507-agent"
                                        :provider-id :fake
                                        :model "r507-model"
                                        :session-id "r507-session"
                                        :system-prompt "be brief"))))
      (is (getf response :ok))
      (is (eq :fake (getf (getf response :result) :provider-id)))
      (is (equal "r507-model" (getf (getf response :result) :model))))
    (let* ((response (r507-request service :agent/prompt
                                   '(:agent-id "r507-agent"
                                     :prompt "hello contract"
                                     :wait t)))
           (result (getf response :result)))
      (is (getf response :ok))
      (is (eq :completed (getf result :status)))
      (is (string= "contract answer" (getf result :final-message)))
      (is (= 1 (getf result :turns))))
    (let ((response (r507-request service :session/get '(:id "r507-session"))))
      (is (getf response :ok))
      (let* ((detail (getf response :result))
             (messages (getf detail :messages)))
        (is (equal '(:system :user :assistant)
                   (mapcar (lambda (message) (getf message :role))
                           messages)))
        (is (plusp (length (getf detail :steps))))))
    (let* ((follow (getf (r507-request service :follow '(:after 0 :limit 128))
                         :result))
           (events (getf follow :events))
           (types (mapcar (lambda (event) (getf event :type)) events))
           (sequences (mapcar (lambda (event) (getf event :sequence)) events))
           (snapshot (getf (r507-request service :snapshot '()) :result)))
      (is (plusp (length events)))
      (is (equal sequences (sort (copy-list sequences) #'<)))
      (is (member :session.created types))
      (is (member :agent.registered types))
      (is (member :run.started types))
      (is (member :run.finished types))
      (is (equal (getf follow :cursor)
                 (getf (car (last events)) :sequence)))
      (is (= (getf snapshot :cursor) (getf follow :cursor))))
    (let* ((ask (r507-request service :question/ask
                              '(:prompt "Choose one?"
                                :options ("a" "b")
                                :context (:kind :contract))))
           (question-id (getf (getf ask :result) :request-id)))
      (is (getf ask :ok))
      (is (stringp question-id))
      (let ((pending (getf (r507-request service :question/list
                                         '(:pending-only t))
                           :result)))
        (is (= 1 (length pending)))
        (is (string= question-id (getf (first pending) :request-id))))
      (let ((answer (r507-request service :question/answer
                                  (list :request-id question-id :answer "a"))))
        (is (getf answer :ok))
        (is (eq :answered (getf (getf answer :result) :status))))
      (is (null (getf (r507-request service :question/list
                                    '(:pending-only t))
                      :result)))
      (let ((duplicate (r507-request service :question/answer
                                     (list :request-id question-id :answer "b"))))
        (is (not (getf duplicate :ok)))
        (is (eq :question-already-answered
                (getf (getf duplicate :error) :code)))))
    (let ((response (r507-request service :agent/remove
                                  '(:agent-id "r507-agent"))))
      (is (getf response :ok)))
    (let ((response (r507-request service :session/delete
                                  '(:id "r507-session"))))
      (is (getf response :ok))
      (is (eq t (getf (getf response :result) :deleted-p))))
    (let ((missing (r507-request service :session/get '(:id "r507-session"))))
      (is (not (getf missing :ok)))
      (is (eq :not-found (getf (getf missing :error) :code)))))
  ;; Agent approval lifecycle through the same public protocol contract.
  (let* ((token "r507-token")
         (approval-provider
           (make-fake-provider
            :id :approval
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "r507-call"
                               :name :r507-approve
                               :arguments '(:text "hi"))))
                  "approved done")))
         (context (r507-provider-context approval-provider))
         (definition (make-tool-definition
                      :id :r507-approve
                      :description "Approval-gated echo."
                      :parameters (list (make-tool-parameter
                                         :name :text
                                         :type 'string
                                         :required-p t))))
         (registry (make-tool-registry :definitions (list definition)))
         (executed nil)
         (executor (make-standalone-tool-executor
                    :handlers (list :r507-approve
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (setf executed (getf arguments :text))
                                      (format nil "approve:~A"
                                              (getf arguments :text))))
                    :permissions (list (make-tool-permission
                                        :tool-id :r507-approve
                                        :requires-approval-p t))))
         (agent (make-standalone-agent :context context
                            :provider-id :approval
                            :model "r507-model"
                            :tool-registry registry
                            :tool-executor executor))
         (host (make-standalone-control-host :context context
                                  :auth-token token
                                  :event-limit 256))
         (service (ailh-services:ensure-application-service host)))
    (control-host-register-agent host "r507-approval-agent" agent)
    (let* ((start (r507-request service :agent/prompt
                                '(:agent-id "r507-approval-agent"
                                  :prompt "run approval tool")))
           (run-id (getf (getf start :result) :run-id))
           (pending nil))
      (is (getf start :ok))
      (is (stringp run-id))
      (loop repeat 400
            do (setf pending
                     (getf (r507-request service :approval/list
                                         '(:pending-only t))
                           :result))
               (when pending (return))
               (sleep 0.005))
      (is (= 1 (length pending)))
      (when pending
        (let* ((approval (first pending))
               (request-id (getf approval :request-id)))
          (is (eq :pending (getf approval :status)))
          (is (eq :r507-approve (getf approval :tool-id)))
          (is (string= "r507-call" (getf approval :tool-call-id)))
          (let ((decided (r507-request service :approval/decide
                                       (list :request-id request-id
                                             :approved t
                                             :reason "contract approved"))))
            (is (getf decided :ok))
            (is (eq :approved (getf (getf decided :result) :status))))
          (let ((finished (ailh-services:application-service-wait-for-run
                           service run-id :timeout 3)))
            (is (eq :completed (getf finished :status)))
            (is (string= "approved done" (getf finished :final-message))))
          (is (string= "hi" executed))))
      (let* ((events (getf (r507-request service :follow '(:after 0 :limit 128))
                           :result))
             (types (mapcar (lambda (event) (getf event :type))
                            (getf events :events))))
        (is (member :approval.requested types))
        (is (member :approval.decided types))
        (is (member :run.finished types))))))

(test r507-query-command-separation-contract
  (let* ((token "r507-query-token")
         (context (r507-provider-context
                   (make-fake-provider :id :fake :responses '("ok"))))
         (plane (make-control-plane))
         (kernel (make-kernel :context context))
         (store (make-memory-session-backend :sessions (list (make-session :id "r507-query-session"))))
         (host (make-standalone-control-host :plane plane
                                  :session-backend (make-memory-session-backend)
                                  :context context
                                  :agent-factory (make-test-control-agent-factory)
                                  :auth-token token
                                  :event-limit 256))
         (service (ailh-services:ensure-application-service host)))
    (control-kernel-register plane :r507-kernel kernel)
    (control-store-register plane :r507-store store)
    (let* ((capabilities (ailh-services:application-service-capabilities service))
           (query (ailh-services:application-service-query-methods))
           (command (ailh-services:application-service-command-methods))
           (methods (getf capabilities :methods)))
      (is (null (intersection query command :test #'eq)))
      (is (equal query (getf capabilities :query-methods)))
      (is (equal command (getf capabilities :command-methods)))
      (is (null (set-difference methods (append query command) :test #'eq)))
      (is (null (set-difference (append query command) methods :test #'eq)))
      (dolist (method query)
        (is (ailh-services:application-service-query-method-p method))
        (is (not (ailh-services:application-service-command-method-p method))))
      (dolist (method command)
        (is (ailh-services:application-service-command-method-p method))
        (is (not (ailh-services:application-service-query-method-p method))))
      (is (not (ailh-services:application-service-query-method-p :human-command)))
      (is (not (ailh-services:application-service-command-method-p :human-command)))
      (let ((adapter (ailh-protocols:make-control-adapter :service service)))
        (is (equal methods (ailh-protocols:control-adapter-methods adapter)))
        (is (equal query
                   (getf (ailh-protocols:control-adapter-capabilities adapter)
                         :query-methods)))
        (is (equal command
                   (getf (ailh-protocols:control-adapter-capabilities adapter)
                         :command-methods)))))
    (is (getf (r507-request service :session/create
                            '(:id "r507-query-session"
                              :metadata (:owner "r507")))
              :ok))
    (is (getf (r507-request service :agent/create
                            (list :id "r507-query-agent"
                                  :provider-id :fake
                                  :model "r507-model"
                                  :session-id "r507-query-session"))
              :ok))
    (let ((cursor-before (control-host-current-cursor host)))
      (dolist (method (ailh-services:application-service-query-methods))
        (let ((response (r507-request service method
                                      (r507-query-params method))))
          (is (getf response :ok)
              "query method ~S failed: ~S" method response)
          (is (= cursor-before (control-host-current-cursor host))
              "query method ~S advanced cursor" method))))
    (let ((cursor-before (control-host-current-cursor host)))
      (let ((response (r507-request service :session/create
                                    '(:id "r507-query-command-session"))))
        (is (getf response :ok)))
      (is (= (1+ cursor-before) (control-host-current-cursor host))))
    (let ((dispatched nil))
      (ailh-services:application-service-register-human-command
       service
       "status"
       :description "Show status."
       :handler (lambda (arguments context)
                  (declare (ignore context))
                  (setf dispatched arguments)
                  (list :action :none :output "ok")))
      (is (string= "ok"
                   (getf (ailh-services:application-service-dispatch-human-command
                          service "status" "ready")
                         :output)))
      (is (string= "ready" dispatched))
      (is (not (ailh-services:application-service-query-method-p :human-command)))
      (is (not (ailh-services:application-service-command-method-p :human-command)))
      (let* ((follow (getf (r507-request service :follow '(:after 0 :limit 128))
                           :result))
             (types (mapcar (lambda (event) (getf event :type))
                            (getf follow :events))))
        (is (member :human-command.started types))
        (is (member :human-command.finished types))))))

(test r507-span-event-correlation-contract
  (let* ((provider
           (make-fake-provider
            :id :r507
            :responses
            (list (list :content ""
                        :tool-calls
                        (list (make-tool-call
                               :id "r507-event-call"
                               :name :echo
                               :arguments '(:text "hi")))
                        :usage (list :prompt-tokens 5
                                     :completion-tokens 2
                                     :total-tokens 7))
                  (list :content "done"
                        :finish-reason :stop
                        :model "r507-model"
                        :usage (list :prompt-tokens 7
                                     :completion-tokens 3
                                     :total-tokens 10)))))
         (context (r507-provider-context provider))
         (definition (make-tool-definition
                      :id :echo
                      :description "Echo."
                      :parameters (list (make-tool-parameter
                                         :name :text
                                         :type 'string
                                         :required-p t))))
         (executor (make-standalone-tool-executor
                    :handlers (list :echo
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (format nil "echo:~A"
                                              (getf arguments :text))))))
         (agent (make-standalone-agent
                 :context context
                 :provider-id :r507
                 :model "r507-model"
                 :conversation (make-conversation
                                :messages (list (make-user-message "go")))
                 :tool-registry (make-tool-registry :definitions (list definition))
                 :tool-executor executor))
         (collector (make-telemetry-collector))
         (base (make-telemetry-context
                :correlation-id "r507-corr"
                :session-id "r507-session"))
         (result (with-telemetry-collector (collector)
                   (with-telemetry-context (base)
                     (run-agent agent)))))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (let* ((spans (telemetry-collector-spans collector))
           (trace-id (telemetry-context-trace-id base))
           (root (find "agent.run" spans
                       :key (lambda (span) (getf span :name))
                       :test #'string=))
           (root-span-id (and root (getf root :span-id)))
           (span-ids (mapcar (lambda (span) (getf span :span-id)) spans)))
      (is (plusp (length spans)))
      (is (not (null root)))
      (is (not (null root-span-id)))
      (is (not (null (find root-span-id spans
                           :key (lambda (span) (getf span :parent-span-id))
                           :test #'string=)))
          "at least one child span must parent the agent.run span")
      (dolist (span spans)
        (is (string= trace-id (getf span :trace-id)))
        (is (string= "r507-corr" (getf span :correlation-id)))
        (is (string= "r507-session" (getf span :session-id)))
        (is (not (null (getf span :parent-span-id))))
        (is (not (null (getf span :span-id))))
        (is (not (null (getf span :agent-id))))
        (is (not (null (getf span :run-id))))
        (is (eq :ok (getf span :status))))
      (is (= (length span-ids)
             (length (remove-duplicates span-ids :test #'string=)))))
    (let* ((events (session-log-events (agent-event-log agent)))
           (run-events (remove-if-not #'session-event-turn events))
           (trace-id (telemetry-context-trace-id base))
           (recorded-spans (telemetry-collector-spans collector))
           (span-ids (mapcar (lambda (span) (getf span :span-id))
                             recorded-spans)))
      (is (plusp (length run-events)))
      (dolist (event run-events)
        (is (string= trace-id (session-event-trace-id event)))
        (is (string= "r507-corr" (session-event-correlation-id event)))
        (is (not (null (session-event-span-id event)))))
      (is (some (lambda (event)
                  (member (session-event-span-id event)
                          span-ids
                          :test #'string=))
                run-events)
          "session event span ids must correlate with collected spans")
      (let* ((first (first run-events))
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
        (is (string= (session-event-span-id first)
                     (session-event-span-id roundtrip)))
        (is (string= (session-event-correlation-id first)
                     (session-event-correlation-id roundtrip)))))
    (let* ((events (session-log-events (agent-event-log agent)))
           (summary (session-telemetry-summary events))
           (exporter (make-otlp-exporter
                      :endpoint "http://collector.invalid/v1/logs"
                      :timestamp-function
                      (lambda (event)
                        (+ 1000 (* 100 (session-event-sequence event))))))
           (traces (otlp-trace-payload exporter events
                                       :session-id "r507-session"))
           (resource-spans (json-array-items
                            (json-object-get traces "resourceSpans")))
           (scope-spans (json-array-items
                         (json-object-get (first resource-spans) "scopeSpans")))
           (derived-spans (json-array-items
                           (json-object-get (first scope-spans) "spans")))
           (turn-span (find "turn 1" derived-spans
                            :key (lambda (span) (json-object-get span "name"))
                            :test #'string=))
           (model-span (find "model step 1/1" derived-spans
                             :key (lambda (span) (json-object-get span "name"))
                             :test #'string=))
           (turn-spans (remove-if-not
                        (lambda (span)
                          (let ((name (json-object-get span "name")))
                            (and (stringp name)
                                 (search "turn " name))))
                        derived-spans))
           (step-spans (remove-if-not
                        (lambda (span)
                          (let ((name (json-object-get span "name")))
                            (and (stringp name)
                                 (or (search "model step " name)
                                     (search "tool step " name)))))
                        derived-spans)))
      (is (= (length events) (getf summary :events)))
      (is (= 2 (getf summary :turns)))
      (is (= 2 (getf summary :model-steps)))
      (is (= 1 (getf summary :tool-calls)))
      (is (= 0 (getf summary :tool-errors)))
      (is (= 12 (getf summary :prompt-tokens)))
      (is (= 5 (getf summary :completion-tokens)))
      (is (= 17 (getf summary :total-tokens)))
      (is (= 1 (length resource-spans)))
      (is (not (null turn-span)))
      (is (not (null model-span)))
      (is (= 2 (length turn-spans)))
      (is (= 3 (length step-spans)))
      (let ((trace-id (json-object-get turn-span "traceId")))
        (is (= 32 (length trace-id)))
        (dolist (span derived-spans)
          (is (string= trace-id (json-object-get span "traceId")))
          (is (= 16 (length (json-object-get span "spanId"))))
          (is (= 1 (json-object-get (json-object-get span "status")
                                    "code"))))
        (dolist (span turn-spans)
          (is (null (json-object-get span "parentSpanId"))))
        (dolist (span step-spans)
          (let* ((attributes (json-array-items
                              (json-object-get span "attributes")))
                 (turn (r507-json-attribute attributes "ailisp_harness.turn"))
                 (parent-turn (find-if
                               (lambda (candidate)
                                 (string= turn
                                          (r507-json-attribute
                                           (json-array-items
                                            (json-object-get candidate
                                                             "attributes"))
                                           "ailisp_harness.turn")))
                               turn-spans)))
            (is (not (null parent-turn)))
            (is (string= (json-object-get parent-turn "spanId")
                         (json-object-get span "parentSpanId"))))))
      (let* ((turn-start (find-if
                          (lambda (event)
                            (eq :turn-start (session-event-type event)))
                          events))
             (turn-end (find-if
                        (lambda (event)
                          (eq :turn-end (session-event-type event)))
                        events))
             (attributes (json-array-items
                          (json-object-get turn-span "attributes"))))
        (is (not (null turn-start)))
        (is (not (null turn-end)))
        (is (string= (format nil "~D" (session-event-sequence turn-start))
                     (r507-json-attribute
                      attributes "ailisp_harness.event.start_sequence")))
        (is (string= (format nil "~D" (session-event-sequence turn-end))
                     (r507-json-attribute
                      attributes "ailisp_harness.event.end_sequence")))))))
