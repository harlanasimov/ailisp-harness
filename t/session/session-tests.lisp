(in-package #:ailh-tests)

(in-suite :ailh-session)

(defun session-test-backend-save-snapshot (backend value)
  (check-type value session)
  (session-backend-import-session backend value :overwrite t)
  value)

(defun session-test-backend-load-snapshot (backend session-id)
  (unless (session-backend-exists-p backend session-id)
    (error 'unknown-session :session-id session-id))
  (let ((handle (open-session-handle backend session-id :mode :read :recover nil)))
    (unwind-protect
         (let* ((log (session-handle-log handle))
                (messages (session-log-model-messages log))
                (steps (agent-trace-steps (session-log-project-trace log))))
           (make-session :id session-id
                         :metadata (session-handle-metadata handle)
                         :messages messages
                         :steps steps))
      (session-handle-close handle))))

(test session-model-validation-and-copying
  (let* ((user (make-user-message "hello"))
         (assistant (make-assistant-message "hi"))
         (call (make-tool-call :id "c1" :name :echo :arguments (list :text "hi")))
         (model-step (make-model-step :turn 1))
         (tool-step (make-tool-step :turn 1
                                    :tool-call call
                                    :arguments (list :text "hi")
                                    :result "echo:hi"))
         (metadata (list :provider :fake :model "m"))
         (session (make-session :id "session-1"
                                :metadata metadata
                                :messages (list user assistant)
                                :steps (list model-step tool-step))))
    (is (string= "session-1" (session-id session)))
    (is (equal '(:provider :fake :model "m") (session-metadata session)))
    (is (= 2 (session-message-count session)))
    (is (= 2 (session-step-count session)))
    (is (equal (list user assistant) (session-messages session)))
    (is (equal (list model-step tool-step) (session-steps session)))
    (let ((returned-metadata (session-metadata session))
          (returned-messages (session-messages session))
          (returned-steps (session-steps session)))
      (setf (car returned-metadata) :changed
            (car returned-messages) nil
            (car returned-steps) nil)
      (is (equal '(:provider :fake :model "m") (session-metadata session)))
      (is (equal (list user assistant) (session-messages session)))
      (is (equal (list model-step tool-step) (session-steps session)))))
  (signals invalid-session-id (make-session :id ""))
  (signals invalid-session-id (make-session :id nil))
  (signals invalid-session-id (make-session :id 42))
  (signals invalid-session-id (make-session :id "."))
  (signals invalid-session-id (make-session :id ".."))
  (signals invalid-session-id (make-session :id "a/b"))
  (signals invalid-session-id (make-session :id "with space"))
  (signals invalid-session-id (make-session :id (make-string 129 :initial-element #\a)))
  (signals invalid-session (make-session :id "s" :metadata (list :odd)))
  (signals invalid-session (make-session :id "s" :metadata (list "key" 1)))
  (signals invalid-session (make-session :id "s" :metadata (cons :a "b")))
  (signals invalid-session (make-session :id "s" :messages "not-a-list"))
  (signals invalid-session (make-session :id "s" :messages (list "not-a-message")))
  (signals invalid-session (make-session :id "s" :steps "not-a-list"))
  (signals invalid-session (make-session :id "s" :steps (list "not-a-step")))
  (signals invalid-session
    (make-session :id "s"
                  :steps (list (make-instance 'agent-step :turn 1 :kind :custom)))))

(test session-from-agent-captures-snapshot
  (let* ((agent (session-test-ran-agent))
         (session (session-from-agent "agent-run" agent
                                      :metadata (list :provider :fake :model "test-model")))
         (messages (session-messages session))
         (steps (session-steps session)))
    (is (string= "agent-run" (session-id session)))
    (is (equal '(:provider :fake :model "test-model") (session-metadata session)))
    (is (= 5 (session-message-count session)))
    (is (equal '(:system :user :assistant :tool :assistant)
               (mapcar #'message-role messages)))
    (is (string= "sys" (message-content (first messages))))
    (is (string= "go" (message-content (second messages))))
    (is (= 1 (length (message-tool-calls (third messages)))))
    (is (string= "echo:hi" (message-content (fourth messages))))
    (is (string= "c1" (message-tool-call-id (fourth messages))))
    (is (eq :echo (message-tool-name (fourth messages))))
    (is (string= "done" (message-content (fifth messages))))
    (is (= 3 (session-step-count session)))
    (is (typep (first steps) 'model-step))
    (is (typep (second steps) 'tool-step))
    (is (typep (third steps) 'model-step))
    (is (equal '(1 2 3) (mapcar #'agent-step-index steps)))
    (is (equal '(1 1 2) (mapcar #'agent-step-turn steps)))
    (is (equal '(:ok :ok :ok) (mapcar #'agent-step-status steps)))
    (let ((tool-step (second steps)))
      (is (string= "c1" (tool-call-id (tool-step-tool-call tool-step))))
      (is (equal '(:text "hi") (tool-step-arguments tool-step)))
      (is (string= "echo:hi" (tool-step-result tool-step))))
    (conversation-append-message (agent-conversation agent)
                                 (make-user-message "later"))
    (is (= 5 (session-message-count session)))
    (is (equal '(:system :user :assistant :tool :assistant)
               (mapcar #'message-role (session-messages session)))))
  (signals error
    (session-from-agent "bad-agent" 42))
  (signals invalid-session-id
    (session-from-agent "../bad" (session-test-ran-agent))))

(test session-summary-and-description
  (let* ((call (make-tool-call :id "c1" :name :boom))
         (session
           (make-session
            :id "summary-session"
            :metadata (list :kind :test)
            :messages (list (make-user-message "hello"))
            :steps (list (make-model-step :turn 1)
                         (make-tool-step :turn 1
                                         :tool-call call
                                         :result "Tool error: boom"
                                         :status :error
                                         :condition (make-condition 'simple-error
                                                                    :format-control "boom")))))
         (summary (session-summary session))
         (output (with-output-to-string (stream)
                   (is (eq session (describe-session session stream))))))
    (is (string= "summary-session" (getf summary :id)))
    (is (equal '(:kind :test) (getf summary :metadata)))
    (is (= 1 (getf summary :message-count)))
    (is (= 2 (getf summary :step-count)))
    (is (= 1 (getf summary :model-step-count)))
    (is (= 1 (getf summary :tool-step-count)))
    (is (= 1 (getf summary :error-step-count)))
    (is (search "summary-session" output))
    (is (search "messages: 1" output))
    (is (search "error=1" output))))

(test memory-session-backend-snapshot-import-round-trip
  (let* ((first (make-session :id "first-session"
                              :metadata (list :version 1)
                              :messages (list (make-user-message "one"))))
         (second (make-session :id "second-session"
                               :messages (list (make-user-message "two"))))
         (store (make-memory-session-backend)))
    (is (null (session-backend-ids store)))
    (is (not (session-backend-exists-p store "first-session")))
    (is (eq first (session-test-backend-save-snapshot store first)))
    (is (session-backend-exists-p store "first-session"))
    (is (string= "first-session" (session-id (session-test-backend-load-snapshot store "first-session"))))
    (is (equal '("first-session") (session-backend-ids store)))
    (is (eq first (session-test-backend-save-snapshot store first)))
    (is (equal '("first-session") (session-backend-ids store)))
    (let ((updated (make-session :id "first-session"
                                 :metadata (list :version 2)
                                 :messages (list (make-user-message "updated")))))
      (session-test-backend-save-snapshot store updated)
      (is (equal '("first-session") (session-backend-ids store)))
      (is (equal '(:version 2)
                 (session-test-metadata-without-plugin-composition
                  (session-metadata
                   (session-test-backend-load-snapshot store "first-session"))))))
    (session-test-backend-save-snapshot store second)
    (is (equal '("first-session" "second-session")
               (session-backend-ids store)))
    (let ((ids (session-backend-ids store)))
      (setf (car ids) nil)
      (is (equal '("first-session" "second-session")
                 (session-backend-ids store))))
    (is (session-backend-delete store "first-session"))
    (is (not (session-backend-delete store "first-session")))
    (is (not (session-backend-exists-p store "first-session")))
    (is (equal '("second-session") (session-backend-ids store)))
    (handler-case
        (progn
          (session-test-backend-load-snapshot store "first-session")
          (fail "Expected UNKNOWN-SESSION to be signaled."))
      (unknown-session (condition)
        (is (string= "first-session" (unknown-session-id condition)))))
    (let ((seeded (make-memory-session-backend :sessions (list second first))))
      (is (equal '("first-session" "second-session")
                 (session-backend-ids seeded))))
    (signals invalid-session-id (session-test-backend-load-snapshot store "bad/id"))
    (signals invalid-session-id (session-backend-delete store ""))
    (signals error (session-test-backend-save-snapshot store 42))))

(test file-session-backend-snapshot-import-round-trip
  (session-with-temp-dir (directory)
    (let* ((store (make-file-session-backend :directory directory))
           (agent (session-test-ran-agent))
           (original (session-from-agent "agent-run" agent
                                         :metadata (list :provider :fake :model "test-model"))))
      (is (string= (namestring directory)
                   (namestring (file-session-backend-directory store))))
      (is (null (session-backend-ids store)))
      (is (not (session-backend-exists-p store "agent-run")))
      (is (eq original (session-test-backend-save-snapshot store original)))
      (is (session-backend-exists-p store "agent-run"))
      (is (probe-file (merge-pathnames "agent-run/gen1.sexp" directory)))
      (is (probe-file (merge-pathnames "agent-run/journal.sexp" directory)))
      (is (equal '("agent-run") (session-backend-ids store)))
      (let ((loaded (session-test-backend-load-snapshot store "agent-run")))
        (is (not (eq original loaded)))
        (is (string= "agent-run" (session-id loaded)))
        (is (equal '(:provider :fake :model "test-model")
                   (session-test-metadata-without-plugin-composition
                    (session-metadata loaded))))
        (let ((original-messages (session-messages original))
              (loaded-messages (session-messages loaded)))
          (is (= 5 (length loaded-messages)))
          (is (equal (mapcar #'message-role original-messages)
                     (mapcar #'message-role loaded-messages)))
          (is (equal (mapcar #'message-content original-messages)
                     (mapcar #'message-content loaded-messages)))
          (is (equal (mapcar #'message-tool-call-id original-messages)
                     (mapcar #'message-tool-call-id loaded-messages)))
          (is (equal (mapcar #'message-tool-name original-messages)
                     (mapcar #'message-tool-name loaded-messages)))
          (let ((original-call (first (message-tool-calls (third original-messages))))
                (loaded-call (first (message-tool-calls (third loaded-messages)))))
            (is (string= (tool-call-id original-call) (tool-call-id loaded-call)))
            (is (eq (tool-call-name original-call) (tool-call-name loaded-call)))
            (is (equal (tool-call-arguments original-call)
                       (tool-call-arguments loaded-call)))))
        (let* ((original-steps (session-steps original))
               (loaded-steps (session-steps loaded))
               (first-model (first loaded-steps))
               (tool-step (second loaded-steps))
               (second-model (third loaded-steps))
               (response (model-step-response first-model)))
          (is (= 3 (length loaded-steps)))
          (is (typep first-model 'model-step))
          (is (typep tool-step 'tool-step))
          (is (typep second-model 'model-step))
          (is (equal '(1 2 3) (mapcar #'agent-step-index loaded-steps)))
          (is (equal '(1 1 2) (mapcar #'agent-step-turn loaded-steps)))
          (is (equal '(:ok :ok :ok) (mapcar #'agent-step-status loaded-steps)))
          (is (null (agent-step-condition tool-step)))
          (let* ((request (model-step-request first-model))
                 (tools (completion-request-tools request))
                 (definition (first tools)))
            (is (string= "test-model" (completion-request-model request)))
            (is (= 2 (length (completion-request-messages request))))
            (is (null (completion-request-temperature request)))
            (is (null (completion-request-max-tokens request)))
            (is (= 1 (length tools)))
            (is (eq :echo (tool-definition-id definition)))
            (is (string= "Echo text." (tool-definition-description definition)))
            (is (= 2 (length (tool-definition-parameters definition))))
            (let ((text-parameter (first (tool-definition-parameters definition)))
                  (repeat-parameter (second (tool-definition-parameters definition))))
              (is (eq :text (tool-parameter-name text-parameter)))
              (is (eq 'string (tool-parameter-type text-parameter)))
              (is (string= "Text to echo." (tool-parameter-description text-parameter)))
              (is (tool-parameter-required-p text-parameter))
              (is (not (tool-parameter-default-supplied-p text-parameter)))
              (is (eq :repeat (tool-parameter-name repeat-parameter)))
              (is (= 1 (tool-parameter-default repeat-parameter)))
              (is (tool-parameter-default-supplied-p repeat-parameter))))
          (let ((response-message (completion-response-message response))
                (usage (completion-response-usage response)))
            (is (eq :assistant (message-role response-message)))
            (is (string= "" (message-content response-message)))
            (is (= 1 (length (message-tool-calls response-message))))
            (is (eq :tool-calls (completion-response-finish-reason response)))
            (is (= 5 (token-usage-prompt-tokens usage)))
            (is (= 2 (token-usage-completion-tokens usage)))
            (is (= 7 (token-usage-total-tokens usage))))
          (let ((loaded-call (tool-step-tool-call tool-step)))
            (is (string= "c1" (tool-call-id loaded-call)))
            (is (eq :echo (tool-call-name loaded-call)))
            (is (equal '(:text "hi") (tool-call-arguments loaded-call)))
            (is (equal '(:text "hi") (tool-step-arguments tool-step)))
            (is (string= "echo:hi" (tool-step-result tool-step))))
          (let ((second-request (model-step-request second-model))
                (second-response (model-step-response second-model)))
            (is (= 4 (length (completion-request-messages second-request))))
            (is (= 1 (length (completion-request-tools second-request))))
            (is (string= "done"
                         (message-content (completion-response-message second-response))))
            (is (eq :stop (completion-response-finish-reason second-response))))
          (is (equal (mapcar #'agent-step-status original-steps)
                     (mapcar #'agent-step-status loaded-steps)))))
      (let ((updated (make-session :id "agent-run"
                                   :metadata (list :version 2)
                                   :messages (list (make-user-message "replacement")))))
        (session-test-backend-save-snapshot store updated)
        (let ((loaded (session-test-backend-load-snapshot store "agent-run")))
          (is (= 1 (session-message-count loaded)))
          (is (equal '(:version 2)
                     (session-test-metadata-without-plugin-composition
                      (session-metadata loaded))))))
      (let ((alpha (make-session :id "alpha" :messages (list (make-user-message "a"))))
            (beta (make-session :id "beta" :messages (list (make-user-message "b")))))
        (session-test-backend-save-snapshot store beta)
        (session-test-backend-save-snapshot store alpha)
        (is (equal '("agent-run" "alpha" "beta")
                   (session-backend-ids store))))
      (is (session-backend-delete store "alpha"))
      (is (not (session-backend-delete store "alpha")))
      (is (not (session-backend-exists-p store "alpha")))
      (handler-case
          (progn
            (session-test-backend-load-snapshot store "missing")
            (fail "Expected UNKNOWN-SESSION to be signaled."))
        (unknown-session (condition)
          (is (string= "missing" (unknown-session-id condition)))))
      (signals invalid-session-id (session-test-backend-load-snapshot store "bad/id"))
      (signals invalid-session-id (session-backend-delete store ""))))
  (session-with-temp-dir (directory)
    (let ((store (make-file-session-backend :directory directory)))
      (let ((broken (merge-pathnames "broken.sexp" directory))
            (trailing (merge-pathnames "trailing.sexp" directory))
            (version (merge-pathnames "version.sexp" directory))
            (unsafe (merge-pathnames "unsafe.sexp" directory)))
        (session-test-write-text broken "(:ailisp-harness-session :version 1")
        (session-test-write-text
         trailing
         "(:ailisp-harness-session :version 1 :id \"trailing\" :metadata nil :messages nil :steps nil) extra")
        (session-test-write-text
         version
         "(:ailisp-harness-session :version 99 :id \"version\" :metadata nil :messages nil :steps nil)")
        (session-test-write-text unsafe "#.(error \"should not execute\")"))
      (signals invalid-session-data (session-test-backend-load-snapshot store "broken"))
      (signals invalid-session-data (session-test-backend-load-snapshot store "trailing"))
      (signals invalid-session-data (session-test-backend-load-snapshot store "version"))
      (signals invalid-session-data (session-test-backend-load-snapshot store "unsafe"))
      (let ((target (merge-pathnames "mismatch.sexp" directory)))
        (with-open-file (stream target
                                :direction :output
                                :if-exists :supersede
                                :if-does-not-exist :create
                                :external-format :utf-8)
          (let ((*print-readably* t))
            (prin1 (encode-session-snapshot (make-session :id "agent-run")) stream)
            (terpri stream)))
        (signals invalid-session-data (session-test-backend-load-snapshot store "mismatch"))))
    (signals invalid-session-store
      (make-file-session-backend :directory "relative/session-store/"))
    (signals invalid-session-store (make-file-session-backend :directory nil))
    (signals invalid-session-store (make-file-session-backend :directory 42))
    (let ((plain-file (session-test-write-text
                       (merge-pathnames "plain.txt" directory) "not a directory")))
      (signals invalid-session-store
        (make-file-session-backend :directory plain-file)))
    (let* ((blocked-path (merge-pathnames "blocked-store/" directory))
           (store (make-file-session-backend :directory blocked-path)))
      (session-test-write-text
       (string-right-trim "/" (namestring blocked-path))
       "blocking file")
      (signals session-persistence-error
        (session-test-backend-save-snapshot store (make-session :id "blocked"))))))

(test file-session-backend-condition-replay
  (session-with-temp-dir (directory)
    (let* ((provider (make-fake-provider
                      :id :fake
                      :responses (list (list :kind :authentication
                                             :message "bad key"))))
           (context (make-context))
           (agent (make-standalone-agent :context context
                              :provider-id :fake
                              :model "test-model"
                              :system-prompt "sys"))
           (store (make-file-session-backend :directory directory)))
      (install-provider-registry
       context
       (make-provider-registry :providers (list provider)))
      (install-default-model-gateway context)
      (handler-case
          (progn
            (run-agent agent)
            (fail "Expected PROVIDER-AUTHENTICATION-ERROR to be signaled."))
        (provider-authentication-error () nil))
      (let* ((original (session-from-agent "failed-run" agent))
             (original-step (first (session-steps original))))
        (is (= 1 (session-step-count original)))
        (is (typep original-step 'model-step))
        (is (eq :error (agent-step-status original-step)))
        (is (typep (agent-step-condition original-step) 'provider-authentication-error))
        (session-test-backend-save-snapshot store original)
        (let* ((loaded (session-test-backend-load-snapshot store "failed-run"))
               (loaded-step (first (session-steps loaded)))
               (condition (agent-step-condition loaded-step)))
          (is (eq :error (agent-step-status loaded-step)))
          (is (typep condition 'session-replayed-condition))
          (is (search "PROVIDER-AUTHENTICATION-ERROR"
                      (session-replayed-condition-type-name condition)))
          (is (search "bad key" (session-replayed-condition-message condition))))))))

(test session-replay-reconstructs-agent-state
  (let* ((agent (session-test-ran-agent))
         (session (session-from-agent "replay-run" agent
                                      :metadata (list :note "replay")))
         (conversation (restore-session-conversation session))
         (trace (restore-session-trace session))
         (replay (replay-session session)))
    (is (typep conversation 'conversation))
    (is (= 5 (conversation-length conversation)))
    (is (equal (mapcar #'message-role (conversation-messages conversation))
               '(:system :user :assistant :tool :assistant)))
    (is (typep trace 'agent-trace-log))
    (is (= 3 (agent-trace-length trace)))
    (is (equal '(1 2 3) (mapcar #'agent-step-index (agent-trace-steps trace))))
    (is (equal '(:model-call :tool-call :model-call)
               (mapcar #'agent-step-kind (agent-trace-steps trace))))
    (is (equal '(:ok :ok :ok)
               (mapcar #'agent-step-status (agent-trace-steps trace))))
    (is (string= "replay-run" (session-replay-session-id replay)))
    (is (equal '(:note "replay") (session-replay-metadata replay)))
    (is (typep (session-replay-conversation replay) 'conversation))
    (is (typep (session-replay-trace replay) 'agent-trace-log))
    (is (= 5 (conversation-length (session-replay-conversation replay))))
    (is (= 3 (agent-trace-length (session-replay-trace replay))))
    (is (not (eq (first (session-steps session))
                 (first (agent-trace-steps (session-replay-trace replay))))))
    (let ((metadata (session-replay-metadata replay)))
      (setf (car metadata) :changed)
      (is (equal '(:note "replay") (session-replay-metadata replay))))
    (conversation-append-message (session-replay-conversation replay)
                                 (make-user-message "extra"))
    (is (= 6 (conversation-length (session-replay-conversation replay))))
    (is (= 5 (conversation-length
              (session-replay-conversation (replay-session session)))))
    (is (string= "echo:hi"
                 (tool-step-result (second (agent-trace-steps
                                            (session-replay-trace replay))))))
    (is (= 3 (agent-trace-length
              (session-replay-trace (replay-session session)))))))


(test session-plugin-composition-validation-migration-and-report
  (let* ((composition (session-test-plugin-composition))
         (normalized (validate-session-plugin-composition composition))
         (legacy (migrate-session-plugin-composition nil))
         (metadata (list :owner "team"))
         (with-composition
           (session-metadata-with-plugin-composition metadata composition)))
    (is (session-plugin-composition-p composition))
    (is (equal normalized composition))
    (is (equal legacy
               (list :schema-version +session-plugin-composition-schema-version+
                     :status :legacy-unrecorded
                     :plugins nil
                     :service-providers nil)))
    (is (equal normalized (session-metadata-plugin-composition with-composition)))
    (is (equal legacy
               (session-metadata-plugin-composition metadata :migrate t)))
    (is (null (session-metadata-plugin-composition metadata)))
    (is (equal "team" (getf with-composition :owner)))
    (is (= 1 (loop for (key nil) on with-composition by #'cddr
                   count (eq key +session-plugin-composition-metadata-key+))))
    (let ((replaced
            (session-metadata-with-plugin-composition
             with-composition
             (session-test-plugin-composition
              :status :legacy-unrecorded
              :plugins nil
              :service-providers nil))))
      (is (= 1 (loop for (key nil) on replaced by #'cddr
                     count (eq key +session-plugin-composition-metadata-key+))))
      (is (equal :legacy-unrecorded
                 (getf (getf replaced +session-plugin-composition-metadata-key+)
                       :status))))
    (signals invalid-session-plugin-composition
      (validate-session-plugin-composition
       (list :schema-version 2 :plugins nil :service-providers nil)))
    (signals invalid-session-plugin-composition
      (validate-session-plugin-composition
       (list :schema-version 1
             :plugins (list (list :plugin-id :bad :version 42))
             :service-providers nil)))
    (signals invalid-session-plugin-composition
      (validate-session-plugin-composition
       (list :schema-version 1
             :plugins nil
             :service-providers
             (list (list :service-id :svc
                         :plugin-id :plugin
                         :contract-version "1.0"
                         :unknown-key t)))))
    (let ((report (session-plugin-composition-report nil :current composition)))
      (is (getf report :compatible-p))
      (is (eq :migrated (getf report :status)))
      (is (eq :legacy-unrecorded (getf report :migration)))
      (is (null (getf report :mismatches))))
    (let ((report (session-plugin-composition-report composition :current composition)))
      (is (getf report :compatible-p))
      (is (eq :compatible (getf report :status)))
      (is (eq :none (getf report :migration)))
      (is (null (getf report :mismatches))))
    (let* ((changed
             (session-test-plugin-composition
              :plugins '((:plugin-id :core/example
                          :version "0.3.2"
                          :status :started
                          :service-contracts
                          ((:service-id :example-service
                            :contract-version "1.0")))
                         (:plugin-id :core/extra
                          :version "1.0.0"
                          :status :started
                          :service-contracts nil))
              :service-providers
              '((:service-id :example-service
                 :plugin-id :core/other
                 :contract-version "1.0"
                 :protected-p nil))))
           (report
             (session-plugin-composition-report composition :current changed))
           (kinds (mapcar (lambda (mismatch) (getf mismatch :kind))
                          (getf report :mismatches))))
      (is (getf report :compatible-p))
      (is (eq :compatible (getf report :status)))
      (is (member :plugin-version-changed kinds))
      (is (member :service-provider-changed kinds)))
    (let* ((incompatible
             (session-test-plugin-composition
              :plugins '((:plugin-id :core/other
                          :version "0.3.1"
                          :status :started
                          :service-contracts nil))
              :service-providers
              '((:service-id :example-service
                 :plugin-id :core/other
                 :contract-version "2.0"
                 :protected-p nil))))
           (report
             (session-plugin-composition-report composition :current incompatible))
           (kinds (mapcar (lambda (mismatch) (getf mismatch :kind))
                          (getf report :mismatches))))
      (is (not (getf report :compatible-p)))
      (is (eq :incompatible (getf report :status)))
      (is (member :missing-plugin kinds))
      (is (member :contract-version-incompatible kinds))
      (signals session-plugin-composition-incompatible
        (assert-session-plugin-composition-compatible
         composition :current incompatible)))))

(test session-plugin-composition-import-fork-export-and-replay
  (let* ((backend (make-memory-session-backend))
         (composition (session-test-plugin-composition))
         (changed
           (session-test-plugin-composition
            :plugins '((:plugin-id :core/example
                        :version "0.3.2"
                        :status :started
                        :service-contracts
                        ((:service-id :example-service
                          :contract-version "1.0"))))
            :service-providers
            '((:service-id :example-service
               :plugin-id :core/example
               :contract-version "1.0"
               :protected-p nil))))
         (incompatible
           (session-test-plugin-composition :plugins nil :service-providers nil)))
    (session-backend-import-session
     backend
     (make-session :id "composition-legacy" :metadata (list :owner "team")))
    (let ((handle (open-session-handle backend "composition-legacy" :mode :read)))
      (unwind-protect
           (let* ((metadata (session-handle-metadata handle))
                  (recorded
                    (getf metadata +session-plugin-composition-metadata-key+))
                  (export-data
                    (session-handle-export-data handle :plugin-composition composition))
                  (markdown
                    (session-handle-export-markdown handle :plugin-composition composition)))
             (is (eq :legacy-unrecorded (getf recorded :status)))
             (is (equal composition (getf export-data :plugin-composition)))
             (is (eq :migrated
                     (getf (getf export-data :plugin-composition-report)
                           :status)))
             (is (equal composition
                        (getf (getf export-data :metadata)
                              +session-plugin-composition-metadata-key+)))
             (is (search "Plugin composition:" markdown)))
        (session-handle-close handle)))
    (let ((fork (session-fork backend "composition-legacy" "composition-legacy-fork"
                              :plugin-composition changed)))
      (unwind-protect
           (progn
             (is (equal changed
                        (getf (session-handle-metadata fork)
                              +session-plugin-composition-metadata-key+)))
             (is (equal (list :forked-from "composition-legacy" :fork-sequence 0)
                        (session-lineage fork))))
        (session-handle-close fork)))
    (let ((source
            (make-session
             :id "composition-recorded"
             :metadata (session-metadata-with-plugin-composition
                        nil composition))))
      (is (string= "composition-recorded"
                   (session-backend-import-session
                    backend source :plugin-composition changed)))
      (let ((handle (open-session-handle backend "composition-recorded" :mode :read)))
        (unwind-protect
             (is (equal changed
                        (getf (session-handle-metadata handle)
                              +session-plugin-composition-metadata-key+)))
          (session-handle-close handle)))
      (signals session-plugin-composition-incompatible
        (session-backend-import-session
         backend
         (make-session
          :id "composition-bad-import"
          :metadata (session-metadata-with-plugin-composition nil composition))
         :plugin-composition incompatible))
      (is (not (session-backend-exists-p backend "composition-bad-import")))
      (signals session-plugin-composition-incompatible
        (session-backend-import-session
         backend
         (make-session
          :id "composition-recorded"
          :metadata (session-metadata-with-plugin-composition nil composition))
         :overwrite t
         :plugin-composition incompatible))
      (is (session-backend-exists-p backend "composition-recorded")))
    (let* ((session
             (make-session
              :id "composition-replay"
              :metadata (session-metadata-with-plugin-composition nil composition)))
           (replay (replay-session session))
           (report (session-replay-plugin-composition-report replay)))
      (is (eq :validated (getf report :status)))
      (is (equal composition (getf report :recorded))))
    (signals invalid-session-plugin-composition
      (replay-session
       (make-session
        :id "composition-bad-replay"
        :metadata (list +session-plugin-composition-metadata-key+
                        (list :schema-version 99)))))
    (let ((handle (open-session-handle backend "composition-recorded" :mode :read)))
      (unwind-protect
           (let* ((export-data
                    (session-handle-export-data
                     handle :plugin-composition incompatible))
                  (report (getf export-data :plugin-composition-report)))
             (is (not (getf report :compatible-p)))
             (is (eq :incompatible (getf report :status))))
        (session-handle-close handle)))))
