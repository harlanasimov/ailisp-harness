(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.session)

(defmacro session-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "lisp-harness-session-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree (uiop:ensure-directory-pathname (truename ,path))
                                       :validate t :if-does-not-exist :ignore))))))

(defun session-test-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun session-test-sample-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter
                      :name :text
                      :type 'string
                      :description "Text to echo."
                      :required-p t)
                     (make-tool-parameter
                      :name :repeat
                      :type 'integer
                      :description "Repeat count."
                      :default 1))))

(defun session-test-ran-agent (&key (provider-id :fake) (model "test-model")
                                    responses)
  "Create and run a deterministic tool-calling agent; return the agent."
  (let* ((effective-responses
           (or responses
               (list (list :tool-calls
                           (list (list :id "c1"
                                       :name :echo
                                       :arguments (list :text "hi")))
                           :usage (list :prompt-tokens 5 :completion-tokens 2))
                     (list :content "done"
                           :finish-reason :stop
                           :model model
                           :usage (list :prompt-tokens 7 :completion-tokens 3)))))
         (provider (make-fake-provider :id provider-id :responses effective-responses))
         (context (make-context))
         (definition (session-test-sample-definition))
         (executor
           (make-tool-executor
            :handlers
            (list :echo
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (format nil "echo:~A" (getf arguments :text))))))
         (registry (make-tool-registry :definitions (list definition)))
         (conversation (make-conversation
                        :system-prompt "sys"
                        :messages (list (make-user-message "go"))))
         (agent (make-agent :context context
                            :provider-id provider-id
                            :model model
                            :conversation conversation
                            :tool-registry registry
                            :tool-executor executor)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (run-agent agent)
    agent))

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
                  :steps (list (make-instance '<agent-step> :turn 1 :kind :custom)))))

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
    (is (typep (first steps) '<model-step>))
    (is (typep (second steps) '<tool-step>))
    (is (typep (third steps) '<model-step>))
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

(test memory-session-store-round-trip
  (let* ((first (make-session :id "first-session"
                              :metadata (list :version 1)
                              :messages (list (make-user-message "one"))))
         (second (make-session :id "second-session"
                               :messages (list (make-user-message "two"))))
         (store (make-memory-session-store)))
    (is (null (session-store-ids store)))
    (is (not (session-store-contains-p store "first-session")))
    (is (eq first (session-store-save store first)))
    (is (session-store-contains-p store "first-session"))
    (is (string= "first-session" (session-id (session-store-load store "first-session"))))
    (is (equal '("first-session") (session-store-ids store)))
    (is (eq first (session-store-save store first)))
    (is (equal '("first-session") (session-store-ids store)))
    (let ((updated (make-session :id "first-session"
                                 :metadata (list :version 2)
                                 :messages (list (make-user-message "updated")))))
      (session-store-save store updated)
      (is (equal '("first-session") (session-store-ids store)))
      (is (equal '(:version 2)
                 (session-metadata (session-store-load store "first-session")))))
    (session-store-save store second)
    (is (equal '("first-session" "second-session")
               (session-store-ids store)))
    (let ((ids (session-store-ids store)))
      (setf (car ids) nil)
      (is (equal '("first-session" "second-session")
                 (session-store-ids store))))
    (is (session-store-delete store "first-session"))
    (is (not (session-store-delete store "first-session")))
    (is (not (session-store-contains-p store "first-session")))
    (is (equal '("second-session") (session-store-ids store)))
    (handler-case
        (progn
          (session-store-load store "first-session")
          (fail "Expected UNKNOWN-SESSION to be signaled."))
      (unknown-session (condition)
        (is (string= "first-session" (unknown-session-id condition)))))
    (let ((seeded (make-memory-session-store :sessions (list second first))))
      (is (equal '("second-session" "first-session")
                 (session-store-ids seeded))))
    (signals invalid-session-id (session-store-load store "bad/id"))
    (signals invalid-session-id (session-store-delete store ""))
    (signals error (session-store-save store 42))))

(test file-session-store-round-trip
  (session-with-temp-dir (directory)
    (let* ((store (make-file-session-store :directory directory))
           (agent (session-test-ran-agent))
           (original (session-from-agent "agent-run" agent
                                         :metadata (list :provider :fake :model "test-model"))))
      (is (string= (namestring directory)
                   (namestring (file-session-store-directory store))))
      (is (null (session-store-ids store)))
      (is (not (session-store-contains-p store "agent-run")))
      (is (eq original (session-store-save store original)))
      (is (session-store-contains-p store "agent-run"))
      (is (probe-file (merge-pathnames "agent-run.sexp" directory)))
      (is (equal '("agent-run") (session-store-ids store)))
      (let ((loaded (session-store-load store "agent-run")))
        (is (not (eq original loaded)))
        (is (string= "agent-run" (session-id loaded)))
        (is (equal '(:provider :fake :model "test-model") (session-metadata loaded)))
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
          (is (typep first-model '<model-step>))
          (is (typep tool-step '<tool-step>))
          (is (typep second-model '<model-step>))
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
        (session-store-save store updated)
        (let ((loaded (session-store-load store "agent-run")))
          (is (= 1 (session-message-count loaded)))
          (is (equal '(:version 2) (session-metadata loaded)))))
      (let ((alpha (make-session :id "alpha" :messages (list (make-user-message "a"))))
            (beta (make-session :id "beta" :messages (list (make-user-message "b")))))
        (session-store-save store beta)
        (session-store-save store alpha)
        (is (equal '("agent-run" "alpha" "beta")
                   (session-store-ids store))))
      (is (session-store-delete store "alpha"))
      (is (not (session-store-delete store "alpha")))
      (is (not (session-store-contains-p store "alpha")))
      (handler-case
          (progn
            (session-store-load store "missing")
            (fail "Expected UNKNOWN-SESSION to be signaled."))
        (unknown-session (condition)
          (is (string= "missing" (unknown-session-id condition)))))
      (signals invalid-session-id (session-store-load store "bad/id"))
      (signals invalid-session-id (session-store-delete store ""))))
  (session-with-temp-dir (directory)
    (let ((store (make-file-session-store :directory directory)))
      (let ((broken (merge-pathnames "broken.sexp" directory))
            (trailing (merge-pathnames "trailing.sexp" directory))
            (version (merge-pathnames "version.sexp" directory))
            (unsafe (merge-pathnames "unsafe.sexp" directory)))
        (session-test-write-text broken "(:lisp-harness-session :version 1")
        (session-test-write-text
         trailing
         "(:lisp-harness-session :version 1 :id \"trailing\" :metadata nil :messages nil :steps nil) extra")
        (session-test-write-text
         version
         "(:lisp-harness-session :version 99 :id \"version\" :metadata nil :messages nil :steps nil)")
        (session-test-write-text unsafe "#.(error \"should not execute\")"))
      (signals invalid-session-data (session-store-load store "broken"))
      (signals invalid-session-data (session-store-load store "trailing"))
      (signals invalid-session-data (session-store-load store "version"))
      (signals invalid-session-data (session-store-load store "unsafe"))
      (let ((source (merge-pathnames "agent-run.sexp" directory))
            (target (merge-pathnames "mismatch.sexp" directory)))
        (session-store-save store (make-session :id "agent-run"))
        (uiop:copy-file source target)
        (signals invalid-session-data (session-store-load store "mismatch"))))
    (signals invalid-session-store
      (make-file-session-store :directory "relative/session-store/"))
    (signals invalid-session-store (make-file-session-store :directory nil))
    (signals invalid-session-store (make-file-session-store :directory 42))
    (let ((plain-file (session-test-write-text
                       (merge-pathnames "plain.txt" directory) "not a directory")))
      (signals invalid-session-store
        (make-file-session-store :directory plain-file)))
    (let* ((blocked-path (merge-pathnames "blocked-store/" directory))
           (store (make-file-session-store :directory blocked-path)))
      (session-test-write-text
       (string-right-trim "/" (namestring blocked-path))
       "blocking file")
      (signals session-persistence-error
        (session-store-save store (make-session :id "blocked"))))))

(test file-session-store-condition-replay
  (session-with-temp-dir (directory)
    (let* ((provider (make-fake-provider
                      :id :fake
                      :responses (list (list :kind :authentication
                                             :message "bad key"))))
           (context (make-context))
           (agent (make-agent :context context
                              :provider-id :fake
                              :model "test-model"
                              :system-prompt "sys"))
           (store (make-file-session-store :directory directory)))
      (install-provider-registry
       context
       (make-provider-registry :providers (list provider)))
      (handler-case
          (progn
            (run-agent agent)
            (fail "Expected PROVIDER-AUTHENTICATION-ERROR to be signaled."))
        (provider-authentication-error () nil))
      (let* ((original (session-from-agent "failed-run" agent))
             (original-step (first (session-steps original))))
        (is (= 1 (session-step-count original)))
        (is (typep original-step '<model-step>))
        (is (eq :error (agent-step-status original-step)))
        (is (typep (agent-step-condition original-step) 'provider-authentication-error))
        (session-store-save store original)
        (let* ((loaded (session-store-load store "failed-run"))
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
    (is (typep conversation '<conversation>))
    (is (= 5 (conversation-length conversation)))
    (is (equal (mapcar #'message-role (conversation-messages conversation))
               '(:system :user :assistant :tool :assistant)))
    (is (typep trace '<agent-trace>))
    (is (= 3 (agent-trace-length trace)))
    (is (equal '(1 2 3) (mapcar #'agent-step-index (agent-trace-steps trace))))
    (is (equal '(:model-call :tool-call :model-call)
               (mapcar #'agent-step-kind (agent-trace-steps trace))))
    (is (equal '(:ok :ok :ok)
               (mapcar #'agent-step-status (agent-trace-steps trace))))
    (is (string= "replay-run" (session-replay-session-id replay)))
    (is (equal '(:note "replay") (session-replay-metadata replay)))
    (is (typep (session-replay-conversation replay) '<conversation>))
    (is (typep (session-replay-trace replay) '<agent-trace>))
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

(test context-session-store-and-agent-persistence
  (let* ((context (make-context))
         (store (make-memory-session-store))
         (agent (session-test-ran-agent)))
    (signals session-store-missing (context-session-store context))
    (signals session-store-missing (load-session-with-context context "missing"))
    (is (eq store (install-session-store context store)))
    (is (eq store (context-session-store context)))
    (let ((saved (persist-agent-session-with-context
                  context "context-run" agent
                  :metadata (list :note "via-context"))))
      (is (typep saved '<session>))
      (is (string= "context-run" (session-id saved))))
    (let ((loaded (load-session-with-context context "context-run")))
      (is (string= "context-run" (session-id loaded)))
      (is (equal '(:note "via-context") (session-metadata loaded)))
      (is (= 5 (session-message-count loaded)))
      (is (= 3 (session-step-count loaded))))
    (let ((saved (persist-agent-session store "direct-run" agent)))
      (is (typep saved '<session>))
      (is (string= "direct-run" (session-id saved))))
    (let ((loaded (session-store-load store "direct-run")))
      (is (string= "direct-run" (session-id loaded)))
      (is (null (session-metadata loaded)))
      (is (= 3 (session-step-count loaded))))
    (let ((manual (make-session :id "manual-run"
                                :messages (list (make-user-message "manual")))))
      (is (eq manual (save-session-with-context context manual)))
      (is (string= "manual-run"
                   (session-id (load-session-with-context context "manual-run")))))
    (signals invalid-session-id
      (persist-agent-session store "bad/id" agent))
    (signals invalid-session
      (persist-agent-session store "bad-metadata" agent :metadata (list :odd)))
    (signals error
      (persist-agent-session 42 "x" agent))
    (signals error
      (install-session-store context 42))
    (signals error
      (install-session-store nil store))))
