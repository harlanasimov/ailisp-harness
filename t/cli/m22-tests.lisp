(in-package #:ailh-tests)

(in-suite :ailh-cli-m22)

(defun m22-provider-row (provider-config)
  (let* ((kind (getf provider-config :kind))
         (provider-id (getf provider-config :id))
         (plugin (ecase kind
                   (:deepseek :provider/deepseek)
                   (:openai-compatible :provider/openai-compatible)))
         (config (loop for (key value) on provider-config by #'cddr
                       unless (eq key :kind)
                         append (list (if (eq key :id) :provider-id key)
                                      value))))
    (list :id (intern (format nil "PROVIDER/~A"
                              (string-upcase (string provider-id)))
                      :keyword)
          :plugin plugin
          :config config)))

(defun m22-provider-profile (id workspace providers
                             &key provider-id (model nil))
  (list :id id
        :workspace-root (namestring workspace)
        :workspace-directory (namestring workspace)
        :plugin-bundles '(:core-base)
        :start-plugins t
        :provider-id provider-id
        :model (or model (getf (first providers) :model))
        :plugins (mapcar #'m22-provider-row providers)))

(test m22-json-run-streaming-stdin-and-error-envelope
  (m21-with-temp-dir (workspace)
    (let ((provider (m22-make-stream-provider
                     (list :deltas '("stdin " "answer")
                           :finish-reason :stop
                           :usage '(:prompt-tokens 6 :completion-tokens 2
                                    :total-tokens 8)))))
      (let ((profile (m21-make-profile provider :workspace-root workspace)))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "run" "--json" "--stream" "-")
                         :profile profile
                         :input (make-string-input-stream (format nil "analyze stdin task~%")))
          (declare (ignore error))
          (is (= 0 code))
          (let* ((lines (m22-json-lines output))
                 (types (m22-json-event-types lines))
                 (finished (find "run.finished" lines
                                 :key (lambda (line) (json-object-get line "type"))
                                 :test #'string=)))
            (is (not (null lines)))
            (is (every (lambda (line)
                         (and (string= "ailisp-harness.run.event"
                                       (json-object-get line "schema"))
                              (= 1 (json-object-get line "version"))))
                       lines))
            (is (member "assistant.delta" types :test #'string=))
            (is (member "run.finished" types :test #'string=))
            (is (string= "stdin answer"
                         (json-object-get (json-object-get finished "data")
                                          "final_message")))
            (is (= 8 (json-object-get (json-object-get (json-object-get finished "data")
                                                       "usage")
                                      "total_tokens")))))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "run" "--json") :profile profile)
          (declare (ignore error))
          (is (= 2 code))
          (let* ((lines (m22-json-lines output))
                 (err-line (find "cli.error" lines
                                 :key (lambda (line) (json-object-get line "type"))
                                 :test #'string=)))
            (is (not (null err-line)))
            (is (string= "usage"
                         (json-object-get (json-object-get err-line "data") "code")))))
        (ignore-errors (runtime-close (headless-profile-runtime profile)))))))

(test m22-json-session-id-resume-and-replay
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sessions (merge-pathnames "sessions/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (let* ((provider (m22-make-stream-provider
                        (list :deltas '("first answer") :finish-reason :stop)
                        (list :deltas '("second answer") :finish-reason :stop)))
             (profile (m21-make-profile
                       provider
                       :workspace-root workspace
                       :session-backend (make-file-session-backend
                                         :directory sessions))))
        (unwind-protect
             (progn
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "run" "--json" "--stream"
                                      "--session-id" "s1" "hello first")
                                :profile profile)
                 (is (= 0 code) "first run failed: ~A" error)
                 (is (search "first answer" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "run" "--json" "--stream"
                                      "--session-id" "s1" "hello second")
                                :profile profile)
                 (is (= 0 code) "second run failed: ~A" error)
                 (is (search "second answer" output)))
               (is (>= (length (fake-provider-calls provider)) 2))
               (let* ((calls (fake-provider-calls provider))
                      (second-request (completion-request-messages
                                       (getf (second calls) :request))))
                 (is (>= (length second-request) 3)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "replay" "s1") :profile profile)
                 (is (= 0 code) "replay failed: ~A" error)
                 (is (search ":REPLAYED-P" output))
                 (is (search ":EVENT-COUNT" output))))
          (ignore-errors (runtime-close (headless-profile-runtime profile))))))))

(test m22-session-lifecycle-cli-fork-export-update-picker
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sessions (merge-pathnames "sessions/" directory))
           (output-file (merge-pathnames "export.json" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (let* ((provider (m22-make-stream-provider
                        (list :deltas '("session content") :finish-reason :stop)))
             (profile (m21-make-profile
                       provider
                       :workspace-root workspace
                       :session-backend (make-file-session-backend
                                         :directory sessions))))
        (unwind-protect
             (progn
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "create" "s1"
                                      "--title" "Original" "--metadata" "team=quant")
                                :profile profile)
                 (is (= 0 code) "create failed: ~A" error)
                 (is (search ":TITLE" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "run" "--json" "--stream"
                                      "--session-id" "s1" "run once")
                                :profile profile)
                 (declare (ignore output))
                 (is (= 0 code) "run failed: ~A" error))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "update" "s1" "--title" "Renamed")
                                :profile profile)
                 (is (= 0 code) "update failed: ~A" error)
                 (is (search "Renamed" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "fork" "s1" "s2"
                                      "--cut-sequence" "1" "--title" "Forked")
                                :profile profile)
                 (is (= 0 code) "fork failed: ~A" error)
                 (is (search ":SOURCE-ID" output))
                 (is (search "\"s1\"" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "export" "s2"
                                      "--format" "json" "--output"
                                      (namestring output-file))
                                :profile profile)
                 (declare (ignore output))
                 (is (= 0 code) "export failed: ~A" error)
                 (is (probe-file output-file)))
               (let ((exported (json-decode
                                (uiop:read-file-string output-file
                                                       :external-format :utf-8))))
                 (is (string= "ailisp-harness.session.transcript"
                              (json-object-get exported "schema")))
                 (is (string= "s2" (json-object-get exported "id")))
                 (is (= 1 (json-object-get exported "event_count")))
                 (is (string= "Forked" (json-object-get exported "title")))
                 (is (not (null (json-object-get exported "lineage")))))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "export" "s2"
                                      "--format" "markdown")
                                :profile profile)
                 (is (= 0 code) "markdown export failed: ~A" error)
                 (is (search "# Session s2" output))
                 (is (search "Event log provenance" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "sessions" "pick")
                                :profile profile
                                :input (make-string-input-stream (format nil "2~%")))
                 (is (= 0 code) "pick failed: ~A" error)
                 (is (search ":ID" output)))
               (multiple-value-bind (code output error)
                   (m21-cli-run (list "context" "s1") :profile profile)
                 (is (= 0 code) "session context failed: ~A" error)
                 (is (search "Session estimated tokens" output))
                 (is (search "Session pressure" output))))
          (ignore-errors (runtime-close (headless-profile-runtime profile))))))))

(test m22-context-model-and-slash-visibility
  (m21-with-temp-dir (workspace)
    (with-open-file (stream (merge-pathnames "AGENTS.md" workspace)
                            :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
      (write-string "Workspace instruction marker." stream))
    (let* ((provider (m22-make-stream-provider
                      (list :deltas '("ok") :finish-reason :stop)))
           (profile (m21-make-profile provider :workspace-root workspace)))
      (unwind-protect
           (progn
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "context" "--with-prompt" "--with-instructions")
                              :profile profile)
               (is (= 0 code) "context failed: ~A" error)
               (is (search "Context:" output))
               (is (search "Prompt sections" output))
               (is (search "AGENTS.md" output))
               (is (search "Workspace instruction marker" output)))
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "model") :profile profile)
               (is (= 0 code) "model failed: ~A" error)
               (is (search "Provider:" output))
               (is (search "Context:" output))
               (is (search "Capabilities:" output))
               (is (search "Credential available" output)))
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "context" "--json") :profile profile)
               (is (= 0 code) "context json failed: ~A" error)
               (let ((decoded (json-decode output)))
                 (is (not (null (json-object-get decoded "model"))))
                 (is (not (null (json-object-get decoded "prompt"))))))
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "chat")
                              :profile profile
                              :input (make-string-input-stream (format nil "/context~%/model~%/quit~%")))
               (is (= 0 code) "chat slash commands failed: ~A" error)
               (is (search "Estimated tokens" output))
               (is (search "Prompt sections" output))
               (is (search "Model:" output)))
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "run" "--json" "--stream" "--compact" "hello")
                              :profile profile)
               (is (= 0 code) "compact run failed: ~A" error)
               (let ((lines (m22-json-lines output)))
                 (is (member "agent.compacted" (m22-json-event-types lines)
                             :test #'string=))
                 (is (member "run.finished" (m22-json-event-types lines)
                             :test #'string=)))))
        (ignore-errors (runtime-close (headless-profile-runtime profile)))))))

(test m22-model-diagnostics-reasoning-effort-and-profile-errors
  (let* ((config (list :kind :openai-compatible
                       :id :oa
                       :model "oa-model"
                       :base-url "https://example.invalid/v1"
                       :credential-env "M22_MISSING_KEY"
                       :reasoning-effort :high
                       :model-capabilities
                       (list (list :model "oa-model"
                                   :context-window 128000
                                   :max-output-tokens 8192
                                   :supports-streaming-p t
                                   :supports-tools-p t
                                   :supports-reasoning-p t))))
         (provider (make-provider-from-config config))
         (request (make-completion-request
                   :model "oa-model"
                   :messages (list (make-message :user "hi"))))
         (body (ailh-llm-providers::%openai-request-body provider request nil))
         (summary (provider-config-summary provider)))
    (is (search "\"reasoning_effort\":\"high\"" body))
    (is (eq :high (getf summary :reasoning-effort)))
    (is (equal (list "oa-model") (getf summary :model-capabilities)))
    (let ((capability (provider-model-capability provider "oa-model")))
      (is (not (null capability)))
      (is (= 128000 (model-capability-context-window capability)))
      (is (model-capability-supports-reasoning-p capability)))
    (is (null (provider-model-capabilities (make-fake-provider :id :fake))))
    (signals invalid-provider-config
      (make-provider-from-config
       (list :kind :deepseek :id :ds :model "deepseek-chat"
             :reasoning-effort :high)))
    (signals invalid-provider-config
      (make-provider-from-config
       (list :kind :openai-compatible :id :oa2 :model "m"
             :reasoning-effort :extreme)))
    (m21-with-temp-dir (directory)
      (let ((profile-file (merge-pathnames "bad-profile.sexp" directory)))
        (m19-write-profile
         profile-file
         (m22-provider-profile
          "bad" directory
          (list (list :kind :deepseek
                      :id :ds
                      :model "deepseek-chat"
                      :reasoning-effort :high))
          :provider-id :ds))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--profile" (namestring profile-file) "model"))
          (declare (ignore output))
          (is (= ailh-cli:+exit-config+ code))
          (is (search "REASONING-EFFORT" (string-upcase error))))))))

(test m22-runtime-model-report-capabilities-and-context
  (let* ((context (make-context))
         (config (make-runtime-config
                  :id "m22-report"
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (provider (make-provider-from-config
                    (list :kind :openai-compatible
                          :id :oa
                          :model "oa-model"
                          :credential-env "M22_MISSING_KEY"
                          :reasoning-effort :medium
                          :model-capabilities
                          (list (list :model "oa-model"
                                      :context-window 64000
                                      :supports-tools-p t
                                      :supports-reasoning-p t)))))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services
                    context config
                    :context-budget (make-context-budget
                                     :context-window 4096
                                     :output-reserve 0)
                    :start-managers nil))))
    (unwind-protect
         (progn
           (install-provider-registry
            context (make-provider-registry :providers (list provider)))
           (let ((report (runtime-model-report runtime :provider-id :oa)))
             (is (getf report :provider-found-p))
             (is (eq :oa (getf report :provider-id)))
             (is (string= "oa-model" (getf report :model)))
             (is (eq :medium (getf report :reasoning-effort)))
             (is (getf report :reasoning-supported-p))
             (is (= 4096 (getf (getf report :context) :effective-window)))
             (is (getf (getf report :context) :configured-explicit-p))
             (is (= 64000 (getf (getf report :context) :model-context-window)))
             (is (eq :plugin (getf (getf report :context) :budget-source)))
             (is (not (getf (getf report :context) :capped-p)))
             (is (not (getf report :credential-available-p)))
             (is (equal (list "oa-model") (getf report :available-models)))))
      (ignore-errors (runtime-close runtime)))))

(test m22-attachments-bounds-completion-and-run-events
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (outside (merge-pathnames "outside.txt" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist (merge-pathnames "sub/" workspace))
      (let* ((provider (m22-make-stream-provider
                        (list :deltas '("attached answer") :finish-reason :stop)))
             (profile (m21-make-profile provider :workspace-root workspace)))
      (m19-write-text (merge-pathnames "notes.txt" workspace) "notes content")
      (m19-write-text (merge-pathnames "sub/data.md" workspace) "data content")
      (m19-write-text (merge-pathnames ".hidden" workspace) "hidden content")
      (m19-write-text outside "outside content")
      (with-open-file (stream (merge-pathnames "binary.bin" workspace)
                              :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :element-type '(unsigned-byte 8))
        (write-byte 65 stream)
        (write-byte 0 stream)
        (write-byte 66 stream))
      (let ((config (runtime-config (headless-profile-runtime profile))))
        (multiple-value-bind (prompt attachments)
            (service-ingest-attachments "please inspect @notes.txt and @sub/data.md" nil config)
          (is (= 2 (length attachments)))
          (is (search "notes content" prompt))
          (is (search "data content" prompt))
          (is (search "Attached files:" prompt))
          (is (every (lambda (entry) (eq :inline (getf entry :source))) attachments)))
        (multiple-value-bind (prompt attachments)
            (service-ingest-attachments "explicit attach" (list "notes.txt") config)
          (is (= 1 (length attachments)))
          (is (eq :flag (getf (first attachments) :source)))
          (is (search "notes content" prompt)))
        (signals invalid-cli-arguments
          (service-ingest-attachments "bad" (list "../outside.txt") config))
        (signals invalid-cli-arguments
          (service-ingest-attachments "binary" (list "binary.bin") config))
        (let ((completions (service-attachment-complete "@" :workspace-root workspace)))
          (is (member "@notes.txt" completions :test #'string=))
          (is (member "@sub/data.md" completions :test #'string=))
          (is (not (member "@.hidden" completions :test #'string=))))
        (let ((completions (service-attachment-complete "@sub" :workspace-root workspace)))
          (is (equal (list "@sub/data.md") completions)))
        (dotimes (index 5)
          (m19-write-text (merge-pathnames (format nil "many-~D.txt" index) workspace)
                          "x"))
        (signals invalid-cli-arguments
          (service-ingest-attachments
           "too many"
           (list "many-0.txt" "many-1.txt" "many-2.txt" "many-3.txt" "many-4.txt")
           config))
        (m19-write-text (merge-pathnames "big.txt" workspace)
                        (make-string 70000 :initial-element #\x))
        (signals invalid-cli-arguments
          (service-ingest-attachments "too big" (list "big.txt") config))
        (dotimes (index 3)
          (m19-write-text (merge-pathnames (format nil "total-~D.txt" index) workspace)
                          (make-string 50000 :initial-element #\x)))
        (signals invalid-cli-arguments
          (service-ingest-attachments
           "too total" (list "total-0.txt" "total-1.txt" "total-2.txt") config)))
      (unwind-protect
           (progn
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "run" "--json" "--stream"
                                    "--attach" "notes.txt" "read attachment")
                              :profile profile)
               (is (= 0 code) "attach run failed: ~A" error)
               (let ((lines (m22-json-lines output)))
                 (is (member "attachment.ingested" (m22-json-event-types lines)
                             :test #'string=))
                 (let ((call (first (fake-provider-calls provider)))
                       (messages nil))
                   (setf messages (completion-request-messages
                                   (getf call :request)))
                   (is (some (lambda (message)
                               (search "notes content" (message-content message)))
                             messages))))
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "run" "--json" "--stream"
                                    "--attach" "notes.txt" "--attach" "notes.txt"
                                    "duplicate")
                              :profile profile)
               (is (= 0 code) "duplicate attach failed: ~A" error)
               (let* ((lines (m22-json-lines output))
                      (attachment-lines
                        (remove-if-not
                         (lambda (line)
                           (string= "attachment.ingested"
                                    (json-object-get line "type")))
                         lines)))
                 (is (= 1 (length attachment-lines))))))
        (ignore-errors (runtime-close (headless-profile-runtime profile))))))))

(test m22-chat-pick-session
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sessions (merge-pathnames "sessions/" directory))
           (provider (m22-make-stream-provider
                      (list :deltas '("ok") :finish-reason :stop)))
           (profile (m21-make-profile
                     provider
                     :workspace-root workspace
                     :session-backend (make-file-session-backend
                                       :directory sessions))))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (unwind-protect
           (progn
             (m21-cli-run (list "sessions" "create" "s1" "--title" "One")
                          :profile profile)
             (m21-cli-run (list "sessions" "create" "s2" "--title" "Two")
                          :profile profile)
             (multiple-value-bind (code output error)
                 (m21-cli-run (list "chat" "--pick-session")
                              :profile profile
                              :input (make-string-input-stream (format nil "2~%/session~%/quit~%")))
               (is (= 0 code) "pick chat failed: ~A" error)
               (is (search "Select session" output))
               (is (search "Session: s2" output))))
        (ignore-errors (runtime-close (headless-profile-runtime profile)))))))
)


(test m22-control-methods-session-lifecycle-and-agent-context
  (m21-with-temp-dir (workspace)
    (let ((provider (make-fake-provider :id :fake :responses (list "answer"))))
      (multiple-value-bind (host runtime context)
          (m21-make-runtime-host provider :workspace-root workspace)
        (declare (ignore context))
        (unwind-protect
             (progn
               (let ((capabilities (control-host-capabilities host)))
                 (is (member :session-update (getf capabilities :features)))
                 (is (member :session-fork (getf capabilities :features)))
                 (is (member :session-export (getf capabilities :features)))
                 (is (member :session-replay (getf capabilities :features)))
                 (is (member :context-reports (getf capabilities :features))))
               (let ((created (control-host-request
                               host :session/create
                               :params (list :id "ctrl-s1" :title "Control title"))))
                 (is (getf created :ok)))
               (let ((response (control-host-request
                                host :session/update
                                :params (list :id "ctrl-s1"
                                              :title "Updated title"
                                              :metadata (list :team "quant")))))
                 (is (getf response :ok))
                 (is (string= "Updated title"
                              (getf (getf (getf response :result) :metadata) :title)))
                 (is (equal "quant"
                            (getf (getf (getf response :result) :metadata) :team))))
               (control-host-create-agent host
                                          :id "ctx-agent"
                                          :provider-id :fake
                                          :model "fake-model"
                                          :session-id "ctrl-s1")
               (let ((run-response (control-host-request
                                    host :agent/prompt
                                    :params (list :agent-id "ctx-agent"
                                                  :prompt "hello"
                                                  :wait t))))
                 (is (getf run-response :ok)))
               (let* ((response (control-host-request
                                 host :session/fork
                                 :params (list :source-id "ctrl-s1"
                                               :new-id "ctrl-s2"
                                               :title "Forked control")))
                      (result (getf response :result)))
                 (is (getf response :ok))
                 (is (string= "ctrl-s2" (getf result :id)))
                 (is (string= "ctrl-s1" (getf result :source-id)))
                 (is (string= "Forked control" (getf result :title))))
               (let* ((response (control-host-request
                                 host :session/export
                                 :params (list :id "ctrl-s1" :format :json)))
                      (result (getf response :result)))
                 (is (getf response :ok))
                 (is (eq :json (getf result :format)))
                 (is (string= "ailisp-harness.session.transcript"
                              (getf (getf result :data) :schema)))
                 (is (plusp (getf (getf result :data) :event-count))))
               (let* ((response (control-host-request
                                 host :session/replay
                                 :params (list :id "ctrl-s1")))
                      (result (getf response :result)))
                 (is (getf response :ok))
                 (is (getf result :replayed-p))
                 (is (plusp (getf result :event-count))))
               (let* ((before (control-host-current-cursor host))
                      (compact-response (control-host-request
                                         host :agent/compact
                                         :params (list :agent-id "ctx-agent"
                                                       :reason "test compact")))
                      (batch (control-host-follow host :after before :limit 32))
                      (types (mapcar (lambda (event) (getf event :type))
                                     (getf batch :events))))
                 (is (getf compact-response :ok))
                 (is (member :agent.compacted types)))
               (let* ((response (control-host-request
                                 host :agent/context
                                 :params (list :agent-id "ctx-agent")))
                      (result (getf response :result)))
                 (is (getf response :ok))
                 (is (string= "ctx-agent" (getf result :agent-id)))
                 (is (not (null (getf result :context-report))))
                 (is (getf (getf result :context-report) :budget))
                 (is (getf (getf result :context-report) :pressure))
                 (is (string= "ctrl-s1" (getf (getf result :session) :id)))
                 (is (not (null (getf (getf result :session) :compaction-state))))))
          (ignore-errors (runtime-close runtime)))))))

(test m22-cli-models-list-command
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (deepseek-profile (merge-pathnames "deepseek-models.sexp" directory))
           (remote-profile (merge-pathnames "remote-models.sexp" directory))
           (error-profile (merge-pathnames "error-models.sexp" directory))
           (home (merge-pathnames "home/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist home)
      (m19-write-profile
       deepseek-profile
       (m22-provider-profile
        "deepseek-models" workspace
        (list (list :kind :deepseek
                    :id :deepseek
                    :model "deepseek-chat"
                    :credential-env "M22_MISSING_KEY"))
        :provider-id :deepseek))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "--profile" (namestring deepseek-profile)
                             "models"))
        (is (= 0 code) "deepseek models failed: ~A" error)
        (is (search "Source: catalog" output))
        (is (search "deepseek-chat" output))
        (is (search "deepseek-reasoner" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "--profile" (namestring deepseek-profile)
                             "models" "missing-provider"))
        (declare (ignore output))
        (is (= 3 code) "unknown provider should exit 3: ~A" error))
      (with-mock-server
          (server
            (lambda (request stream)
              (declare (ignore request))
              (mock-write-response
               stream :status 200
               :headers '(("Content-Type" . "application/json"))
               :body "{\"object\":\"list\",\"data\":[{\"id\":\"local-model\",\"owned_by\":\"mock\"},{\"id\":\"extra-model\",\"owned_by\":\"mock\"}]}")))
        (m19-write-profile
         remote-profile
         (m22-provider-profile
          "remote-models" workspace
          (list (list :kind :openai-compatible
                      :id :oa
                      :model "local-model"
                      :base-url (mock-server-url server)
                      :credential-env "M22_REMOTE_KEY"
                      :model-capabilities
                      (list (list :model "local-model"
                                  :context-window 8192))))
          :provider-id :oa))
        (let ((previous-key (sb-ext:posix-getenv "M22_REMOTE_KEY")))
          (sb-posix:setenv "M22_REMOTE_KEY" "secret" 1)
          (unwind-protect
               (progn
                 (multiple-value-bind (code output error)
                     (m21-cli-run (list "--profile" (namestring remote-profile)
                                        "models" "oa"))
                   (is (= 0 code) "remote models failed: ~A" error)
                   (is (search "Source: remote" output))
                   (is (search "Models (2):" output))
                   (is (search "local-model" output))
                   (is (search "extra-model" output)))
                 (is (= 1 (length (mock-server-requests server))))
                 (let ((request (first (mock-server-requests server))))
                   (is (string= "GET" (getf request :method)))
                   (is (string= "/models" (getf request :path))))
                 (multiple-value-bind (code output error)
                     (m21-cli-run (list "--profile" (namestring remote-profile)
                                        "models" "oa" "--offline"))
                   (is (= 0 code) "offline models failed: ~A" error)
                   (is (search "Source: catalog" output))
                   (is (search "local-model" output))
                   (is (not (search "extra-model" output))))
                 (is (= 1 (length (mock-server-requests server))))
                 (multiple-value-bind (code output error)
                     (m21-cli-run (list "--profile" (namestring remote-profile)
                                        "models" "oa" "--refresh" "--json"))
                   (is (= 0 code) "refresh models json failed: ~A" error)
                   (let ((decoded (json-decode output)))
                     (is (string= "remote" (json-object-get decoded "source")))
                     (is (eq :true (json-object-get decoded "remote_p")))
                     (is (= 2 (json-object-get decoded "model_count")))
                     (is (equal '("local-model" "extra-model")
                                (mapcar (lambda (item)
                                          (json-object-get item "id"))
                                        (json-array-items
                                         (json-object-get decoded "models")))))))
                 (is (= 2 (length (mock-server-requests server))))
                 (with-mock-server
                     (error-server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream :status 401
                          :headers '(("Content-Type" . "application/json"))
                          :body "{\"error\":{\"message\":\"bad key\"}}")))
                   (m19-write-profile
                    error-profile
                    (m22-provider-profile
                     "error-models" workspace
                     (list (list :kind :openai-compatible
                                 :id :oa
                                 :model "local-model"
                                 :base-url (mock-server-url error-server)
                                 :credential-env "M22_REMOTE_KEY"))
                     :provider-id :oa))
                   (multiple-value-bind (code output error)
                       (m21-cli-run (list "--profile" (namestring error-profile)
                                          "models"))
                     (is (= 0 code) "fallback models failed: ~A" error)
                     (is (search "Source: catalog" output))
                     (is (search "Remote query error:" output)))
                   (multiple-value-bind (code output error)
                       (m21-cli-run (list "--profile" (namestring error-profile)
                                          "models" "--refresh"))
                     (declare (ignore output))
                     (is (/= 0 code) "explicit refresh should fail: ~A" error))))
            (if previous-key
                (sb-posix:setenv "M22_REMOTE_KEY" previous-key 1)
                (sb-posix:unsetenv "M22_REMOTE_KEY"))))))))

(test m22-cli-continue-persistent-chat-context
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sessions (merge-pathnames "sessions/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist sessions)
      (let* ((provider (make-fake-provider
                        :id :fake
                        :responses '("first answer" "second answer" "third answer"
                                     "fourth answer" "continued answer")))
             (profile-one (m21-make-profile
                           provider
                           :workspace-root workspace
                           :session-backend (make-file-session-backend
                                             :directory sessions)))
             (profile-two (m21-make-profile
                           provider
                           :workspace-root workspace
                           :session-backend (make-file-session-backend
                                             :directory sessions)))
             (empty-profile (m21-make-profile provider
                                              :workspace-root workspace)))
        (unwind-protect
           (progn
             (multiple-value-bind (code output error)
                 (m21-cli-run '("chat" "--session" "chat-a")
                              :profile profile-one
                              :input (make-string-input-stream
                                      (format nil "first question~%second question~%/quit~%")))
               (is (zerop code) "multi-turn chat failed: ~A" error)
               (is (search "first answer" output))
               (is (search "second answer" output)))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("chat" "--continue")
                              :profile profile-two
                              :input (make-string-input-stream
                                      (format nil "third question~%/quit~%")))
               (is (zerop code) "continued chat failed: ~A" error)
               (is (search "third answer" output)))
             (let* ((calls (fake-provider-calls provider))
                    (request (completion-request-messages
                              (getf (third calls) :request)))
                    (contents (mapcar (lambda (message)
                                        (or (message-content message) ""))
                                      request)))
               (is (= 3 (length calls)))
               (is (some (lambda (text) (search "first question" text)) contents))
               (is (some (lambda (text) (search "first answer" text)) contents))
               (is (some (lambda (text) (search "second question" text)) contents))
               (is (some (lambda (text) (search "second answer" text)) contents))
               (is (eq :user (message-role (car (last request)))))
               (is (string= "third question"
                            (message-content (car (last request))))))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("run" "--session-id" "chat-b" "other question")
                              :profile profile-two)
               (is (zerop code) "seed second session failed: ~A" error)
               (is (string= "fourth answer" (string-trim '(#\Newline) output))))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("run" "--continue" "continued question")
                              :profile profile-two)
               (is (zerop code) "continued run failed: ~A" error)
               (is (string= "continued answer" (string-trim '(#\Newline) output))))
             (let* ((calls (fake-provider-calls provider))
                    (request (completion-request-messages
                              (getf (fifth calls) :request)))
                    (contents (mapcar (lambda (message)
                                        (or (message-content message) ""))
                                      request)))
               (is (= 5 (length calls)))
               (is (some (lambda (text) (search "other question" text)) contents))
               (is (some (lambda (text) (search "fourth answer" text)) contents))
               (is (not (some (lambda (text) (search "first question" text)) contents)))
               (is (string= "continued question"
                            (message-content (car (last request))))))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("chat" "--continue" "--session" "chat-a")
                              :profile profile-two
                              :input (make-string-input-stream ""))
               (declare (ignore output))
               (is (= 2 code))
               (is (search "cannot be combined" error)))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("run" "--continue" "hello")
                              :profile empty-profile)
               (declare (ignore output))
               (is (= 3 code))
               (is (search "No durable session" error)))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("sessions" "list" "--continue")
                              :profile profile-two)
               (declare (ignore output))
               (is (= 2 code))
               (is (search "only supported for run and chat" error))))
          (ignore-errors (runtime-close (headless-profile-runtime profile-one)))
          (ignore-errors (runtime-close (headless-profile-runtime profile-two)))
          (ignore-errors (runtime-close (headless-profile-runtime empty-profile))))))))

(test m22-cli-continue-memory-session
  (m21-with-temp-dir (workspace)
    (let* ((provider (make-fake-provider
                      :id :fake
                      :responses '("memory one" "memory two")))
           (profile (m21-make-profile provider
                                      :workspace-root workspace
                                      :session-backend (make-memory-session-backend))))
      (unwind-protect
           (progn
             (multiple-value-bind (code output error)
                 (m21-cli-run '("run" "--session-id" "mem-1" "remember alpha")
                              :profile profile)
               (is (zerop code) "memory seed run failed: ~A" error)
               (is (string= "memory one" (string-trim '(#\Newline) output))))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("run" "--continue" "what did I say")
                              :profile profile)
               (is (zerop code) "memory continue run failed: ~A" error)
               (is (string= "memory two" (string-trim '(#\Newline) output))))
             (let* ((request (completion-request-messages
                              (getf (second (fake-provider-calls provider)) :request)))
                    (contents (mapcar (lambda (message)
                                        (or (message-content message) ""))
                                      request)))
               (is (some (lambda (text) (search "remember alpha" text)) contents))
               (is (some (lambda (text) (search "memory one" text)) contents))
               (is (string= "what did I say"
                            (message-content (car (last request)))))))
        (ignore-errors (runtime-close (headless-profile-runtime profile)))))))
