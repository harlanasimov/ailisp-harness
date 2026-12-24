(in-package #:ailh-tests)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(in-suite :ailh-acceptance)

;;; Helpers

(defmacro pa-with-temp-dir ((pathname) &body body)
  (let ((base (gensym "BASE"))
        (raw (gensym "RAW")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-pa-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,pathname (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defmacro pa-with-env ((name value) &body body)
  `(let ((previous (sb-ext:posix-getenv ,name)))
     (sb-posix:setenv ,name ,value 1)
     (unwind-protect
          (progn ,@body)
       (if previous
           (sb-posix:setenv ,name previous 1)
           (sb-posix:unsetenv ,name)))))

(defun pa-repo-root ()
  (asdf:system-source-directory "ailh"))

(defun pa-cli-script ()
  (namestring (merge-pathnames "scripts/ailisp-harness" (pa-repo-root))))

(defun pa-mock-script ()
  (namestring (merge-pathnames "t/support/mock-integration-server.lisp"
                               (pa-repo-root))))

(defun pa-sbcl-command ()
  (let* ((argv (first sb-ext:*posix-argv*))
         (probe (and argv (probe-file argv))))
    (if probe
        (namestring (truename probe))
        (error "SBCL executable not found in *POSIX-ARGV*."))))

(defun pa-write-profile (pathname plist)
  (ensure-directories-exist pathname)
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(defun pa-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (write-string text stream))
  path)

(defun pa-read-text (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (with-output-to-string (output)
      (loop for character = (read-char stream nil nil)
            while character
            do (write-char character output)))))

(defun pa-cli-run (arguments &key input profile interactive-p)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (run-cli arguments
                         :input (or input (make-string-input-stream ""))
                         :output output
                         :error-output error-output
                         :profile profile
                         :interactive-p interactive-p)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun pa-cli-subprocess (arguments)
  (sb-ext:with-timeout 120
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (pa-cli-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defun pa-json-lines (text)
  (let ((lines '()))
    (with-input-from-string (stream text)
      (loop for line = (read-line stream nil nil)
            while line
            when (plusp (length (string-trim '(#\Space #\Tab #\Return) line)))
              do (push (json-decode line) lines)))
    (nreverse lines)))

(defun pa-event-type (line)
  (json-object-get line "type"))

(defun pa-json-path (object &rest keys)
  (let ((current object))
    (dolist (key keys current)
      (setf current
            (cond
              ((and (json-object-p current) (stringp key))
               (json-object-get current key))
              ((and (json-array-p current) (integerp key)
                    (< -1 key (length (json-array-items current))))
               (nth key (json-array-items current)))
              (t nil))))))

(defun pa-jobj (&rest entries)
  (make-json-object
   (loop for (key value) on entries by #'cddr
         collect (cons key value))))

(defun pa-jarr (&rest items)
  (make-json-array items))

(defun pa-usage-object ()
  (pa-jobj "prompt_tokens" 12 "completion_tokens" 8 "total_tokens" 20))

(defun pa-count-role (messages role)
  (if (json-array-p messages)
      (count-if (lambda (message)
                  (and (json-object-p message)
                       (string= role (json-object-get message "role"))))
                (json-array-items messages))
      0))

(defun pa-chat-request-tool-count (request)
  (let* ((body (json-decode (getf request :body)))
         (messages (json-object-get body "messages")))
    (pa-count-role messages "tool")))

(defun pa-chat-request-stream-p (request)
  (let* ((body (json-decode (getf request :body)))
         (stream (json-object-get body "stream")))
    (eq stream :true)))

(defstruct pa-mock-state
  (mode :file :type keyword)
  (chat-count 0 :type integer)
  (otlp-requests '())
  (mutex (sb-thread:make-mutex :name "pa-mock-state")))

(defun pa-mock-next-chat-index (state)
  (sb-thread:with-mutex ((pa-mock-state-mutex state))
    (incf (pa-mock-state-chat-count state))))

(defun pa-mock-record-otlp (state path body)
  (sb-thread:with-mutex ((pa-mock-state-mutex state))
    (push (list :path path :body body)
          (pa-mock-state-otlp-requests state))))

(defun pa-mock-clear-otlp (state)
  (sb-thread:with-mutex ((pa-mock-state-mutex state))
    (setf (pa-mock-state-otlp-requests state) '())))

(defun pa-mock-otlp-requests (state)
  (sb-thread:with-mutex ((pa-mock-state-mutex state))
    (reverse (copy-list (pa-mock-state-otlp-requests state)))))

(defun pa-sse-choice-chunk (stream delta &key finish-reason)
  (mock-sse-event
   stream
   (json-encode
    (pa-jobj "id" "chatcmpl-accept"
             "object" "chat.completion.chunk"
             "model" "accept-model"
             "choices"
             (pa-jarr (pa-jobj "index" 0
                               "delta" (or delta (pa-jobj))
                               "finish_reason" (or finish-reason :null)))))))

(defun pa-sse-usage-chunk (stream)
  (mock-sse-event
   stream
   (json-encode
    (pa-jobj "id" "chatcmpl-accept"
             "object" "chat.completion.chunk"
             "model" "accept-model"
             "choices" (pa-jarr)
             "usage" (pa-usage-object)))))

(defun pa-write-chat-tool-response (stream stream-p name arguments call-id)
  (let* ((arguments-json (json-encode arguments))
         (message
           (pa-jobj "role" "assistant"
                    "content" :null
                    "tool_calls"
                    (pa-jarr
                     (pa-jobj "id" call-id
                              "type" "function"
                              "function"
                              (pa-jobj "name" name
                                       "arguments" arguments-json))))))
    (if stream-p
        (progn
          (mock-write-sse-headers stream)
          (pa-sse-choice-chunk
           stream
           (pa-jobj "role" "assistant"
                    "tool_calls"
                    (pa-jarr
                     (pa-jobj "index" 0
                              "id" call-id
                              "type" "function"
                              "function"
                              (pa-jobj "name" name
                                       "arguments" arguments-json)))))
          (pa-sse-choice-chunk stream (pa-jobj) :finish-reason "tool_calls")
          (pa-sse-usage-chunk stream)
          (mock-sse-event stream "[DONE]"))
        (mock-write-response
         stream
         :headers '(("Content-Type" . "application/json"))
         :body
         (json-encode
          (pa-jobj "id" "chatcmpl-accept"
                   "object" "chat.completion"
                   "model" "accept-model"
                   "choices"
                   (pa-jarr
                    (pa-jobj "index" 0
                             "message" message
                             "finish_reason" "tool_calls"))
                   "usage" (pa-usage-object)))))))

(defun pa-write-chat-final-response (stream stream-p text)
  (if stream-p
      (progn
        (mock-write-sse-headers stream)
        (pa-sse-choice-chunk
         stream
         (pa-jobj "role" "assistant" "content" text))
        (pa-sse-choice-chunk stream (pa-jobj) :finish-reason "stop")
        (pa-sse-usage-chunk stream)
        (mock-sse-event stream "[DONE]"))
      (mock-write-response
       stream
       :headers '(("Content-Type" . "application/json"))
       :body
       (json-encode
        (pa-jobj "id" "chatcmpl-accept"
                 "object" "chat.completion"
                 "model" "accept-model"
                 "choices"
                 (pa-jarr
                  (pa-jobj "index" 0
                           "message"
                           (pa-jobj "role" "assistant" "content" text)
                           "finish_reason" "stop"))
                 "usage" (pa-usage-object))))))

(defun pa-mock-respond (state request stream)
  (let ((path (getf request :path)))
    (cond
      ((search "/v1/chat/completions" path)
       (let* ((stream-p (pa-chat-request-stream-p request))
              (tool-count (pa-chat-request-tool-count request))
              (index (pa-mock-next-chat-index state))
              (mode (pa-mock-state-mode state)))
         (case mode
           (:file
            (cond
              ((= index 1)
               (pa-write-chat-tool-response
                stream stream-p "write"
                (pa-jobj "path" "reports/aapl.md"
                         "content" (format nil "# AAPL quant report~%Momentum: positive~%"))
                "call_write_1"))
              ((= index 2)
               (pa-write-chat-tool-response
                stream stream-p "read"
                (pa-jobj "path" "reports/aapl.md")
                "call_read_1"))
              ((= index 3)
               (pa-write-chat-final-response
                stream stream-p
                "AAPL quant report written and verified."))
              (t
               (pa-write-chat-final-response
                stream stream-p
                "Follow-up analysis complete with persisted context."))))
           (:shell
            (if (or (= index 1) (zerop tool-count))
                (pa-write-chat-tool-response
                 stream stream-p "bash"
                 (pa-jobj "command" "printf approved > approved.txt")
                 "call_bash_1")
                (pa-write-chat-final-response
                 stream stream-p "Approval flow complete.")))
           (:mcp
            (if (or (= index 1) (zerop tool-count))
                (pa-write-chat-tool-response
                 stream stream-p "mcp__mock__echo"
                 (pa-jobj "text" "AAPL")
                 "call_mcp_1")
                (pa-write-chat-final-response
                 stream stream-p "MCP analysis complete.")))
           (otherwise
            (pa-write-chat-final-response stream stream-p "Unexpected mock mode.")))))
      ((search "/otlp/" path)
       (pa-mock-record-otlp state path (getf request :body))
       (mock-write-response stream
                            :headers '(("Content-Type" . "application/json"))
                            :body "{}"))
      (t
       (mock-write-response stream :status 404 :body "{}")))))

(defun pa-provider-config (server &key (id :accept) (env-name "AILISP_HARNESS_ACCEPT_KEY"))
  (list :kind :openai-compatible
        :id id
        :base-url (mock-server-url server)
        :endpoint "/v1/chat/completions"
        :model "accept-model"
        :credential-env env-name
        :timeout 10
        :idle-timeout 10
        :include-stream-usage t
        :model-capabilities
        (list (list :model "accept-model"
                    :context-window 32000
                    :max-output-tokens 4096
                    :supports-streaming-p t
                    :supports-streaming-v2-p t
                    :supports-tools-p t
                    :supports-tool-choice-p t
                    :supports-parallel-tool-calls-p t))))

(defun pa-integration-environment (&key (mode "mcp") (behavior ""))
  (append (list (cons :lang "C")
                (cons :mock_mode mode)
                (cons :mock_behavior behavior)
                (cons :path (or (sb-ext:posix-getenv "PATH") "/usr/bin:/bin")))
          (let ((home (sb-ext:posix-getenv "HOME")))
            (when home (list (cons :home home))))
          (let ((sbcl-home (sb-ext:posix-getenv "SBCL_HOME")))
            (when sbcl-home (list (cons :sbcl_home sbcl-home))))))

(defun pa-mcp-config-plist (&key (id "mock") (allow-tools '("echo"))
                                 (deny-tools '("write")))
  (list :id id
        :transport :stdio
        :command (pa-sbcl-command)
        :arguments (list "--script" (pa-mock-script))
        :environment (pa-integration-environment :mode "mcp")
        :working-directory (namestring (pa-repo-root))
        :timeout 10
        :allow-tools allow-tools
        :deny-tools deny-tools
        :tool-loading-policy :eager))

(defun pa-profile-plist (workspace sessions provider-config
                         &key approval-policy mcp-servers)
  (let ((provider-row-config
          (loop for (key value) on provider-config by #'cddr
                unless (eq key :kind)
                  append (list (if (eq key :id) :provider-id key)
                               value))))
    (list :id "product-acceptance"
          :workspace-root (namestring workspace)
          :workspace-directory (namestring workspace)
          :session-directory (namestring sessions)
          :sandbox-mode :workspace-write
          :approval-policy (or approval-policy :never)
          :allow-network-p t
          :provider-id :accept
          :model "accept-model"
          :max-turns 8
          :plugin-bundles '(:core-base :core-tools)
          :start-plugins t
          :plugins
          (append
           (list
            (list :id :provider/accept
                  :plugin :provider/openai-compatible
                  :config provider-row-config)
            (list :id :core/context-budgets
                  :plugin :core/context-budgets
                  :config (list :context-window 32000
                                :output-reserve 512
                                :pressure-threshold 0.8
                                :critical-threshold 0.95))
            (list :id :core/context-compaction
                  :plugin :core/context-compaction
                  :config (list :spill-enabled-p nil)))
           (when mcp-servers
             (list
              (list :id :core/mcp
                    :plugin :core/mcp
                    :config (list :start-p t
                                  :servers mcp-servers))))))))

;;; Scenario 1: real CLI process, streamed tools, durable session, resume, OTLP

(test product-acceptance-cli-e2e-stream-tools-session-resume-and-otlp
  (pa-with-env ("AILISP_HARNESS_ACCEPT_KEY" "sk-acceptance-secret")
    (pa-with-temp-dir (directory)
      (let* ((workspace (merge-pathnames "workspace/" directory))
             (sessions (merge-pathnames "sessions/" directory))
             (profile-file (merge-pathnames "profile.sexp" directory))
             (state (make-pa-mock-state :mode :file)))
        (ensure-directories-exist workspace)
        (ensure-directories-exist sessions)
        (with-mock-server (server (lambda (request stream)
                                    (pa-mock-respond state request stream)))
          (pa-write-profile
           profile-file
           (pa-profile-plist workspace sessions (pa-provider-config server)))
          (multiple-value-bind (code output error)
              (pa-cli-subprocess
               (list "--profile" (namestring profile-file)
                     "run" "--json" "--stream"
                     "--session-id" "accept-e2e"
                     "--title" "AAPL acceptance"
                     "Analyze AAPL and write a quant report."))
            (is (= 0 code) "subprocess acceptance run failed: ~A" error)
            (let* ((lines (pa-json-lines output))
                   (types (mapcar #'pa-event-type lines))
                   (finished (find "run.finished" lines
                                   :key #'pa-event-type
                                   :test #'string=)))
              (is (not (null lines)))
              (is (every (lambda (line)
                           (and (string= "ailisp-harness.run.event"
                                         (json-object-get line "schema"))
                                (= 1 (json-object-get line "version"))))
                         lines))
              (is (member "assistant.delta" types :test #'string=))
              (is (member "tool.requested" types :test #'string=))
              (is (member "tool.started" types :test #'string=))
              (is (member "tool.finished" types :test #'string=))
              (is (string= "AAPL quant report written and verified."
                           (pa-json-path finished "data" "final_message")))
              (is (= 20 (pa-json-path finished "data" "usage" "total_tokens")))
              (is (search "reports/aapl.md" output))
              (is (string= (format nil "# AAPL quant report~%Momentum: positive~%")
                           (pa-read-text
                            (merge-pathnames "reports/aapl.md" workspace))))))
          ;; Session persistence, export, projection, context, model, diagnostics.
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "sessions" "list"))
            (is (zerop code) "sessions list failed: ~A" error)
            (is (search "accept-e2e" output))
            (is (search "AAPL acceptance" output)))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "sessions" "export" "accept-e2e"
                                "--format" "markdown"))
            (is (zerop code) "sessions export failed: ~A" error)
            (is (search "# Session accept-e2e" output))
            (is (search "Analyze AAPL and write a quant report." output))
            (is (search "reports/aapl.md" output))
            (is (search "Momentum: positive" output))
            (is (search "AAPL quant report written and verified." output)))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "sessions" "projection" "accept-e2e"
                                "--with-messages" "--with-trace"))
            (is (zerop code) "sessions projection failed: ~A" error)
            (is (search ":EVENT-COUNT" output))
            (is (search ":MESSAGES" output))
            (is (search ":TRACE" output)))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "context" "accept-e2e" "--with-prompt"))
            (is (zerop code) "context failed: ~A" error)
            (is (search "Session: accept-e2e" output))
            (is (search "Session token usage:" output))
            (is (search "Prompt text:" output)))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file) "model"))
            (is (zerop code) "model failed: ~A" error)
            (is (search "Model: accept-model" output))
            (is (search "Capabilities (accept-model)" output))
            (is (search "streaming-v2=yes" output)))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "diagnostics" "report"))
            (is (zerop code) "diagnostics report failed: ~A" error)
            (is (search ":RUNTIME-ASSEMBLY" output))
            (is (search ":OK COMMON-LISP:T" output)))
          ;; Resume the same durable session in a fresh profile/runtime instance.
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "run" "--json" "--stream"
                                "--session-id" "accept-e2e"
                                "Follow up on the AAPL conclusion."))
            (is (zerop code) "resume run failed: ~A" error)
            (let ((finished (find "run.finished" (pa-json-lines output)
                                  :key #'pa-event-type
                                  :test #'string=)))
              (is (string= "Follow-up analysis complete with persisted context."
                           (pa-json-path finished "data" "final_message")))))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "sessions" "export" "accept-e2e"
                                "--format" "markdown"))
            (is (zerop code) "post-resume export failed: ~A" error)
            (is (search "Follow up on the AAPL conclusion." output))
            (is (search "Follow-up analysis complete with persisted context." output)))
          ;; OTLP trace and metric export over the real HTTP transport.
          (pa-mock-clear-otlp state)
          (multiple-value-bind (code output error)
              (pa-cli-run
               (list "--profile" (namestring profile-file)
                     "export" "otlp" "accept-e2e"
                     "--endpoint" (mock-server-url server "/otlp/v1/logs")
                     "--signal" "traces"))
            (is (zerop code) "OTLP trace export failed: ~A" error)
            (is (search ":EXPORTED-SPANS" output))
            (is (search ":REQUESTS 1" output)))
          (multiple-value-bind (code output error)
              (pa-cli-run
               (list "--profile" (namestring profile-file)
                     "export" "otlp" "accept-e2e"
                     "--endpoint" (mock-server-url server "/otlp/v1/logs")
                     "--signal" "metrics"))
            (is (zerop code) "OTLP metrics export failed: ~A" error)
            (is (search ":EXPORTED-METRICS" output))
            (is (search ":REQUESTS 1" output)))
          (let* ((otlp (pa-mock-otlp-requests state))
                 (trace-request
                   (find "/otlp/v1/traces" otlp
                         :key (lambda (entry) (getf entry :path))
                         :test (lambda (expected path)
                                 (and (stringp path)
                                      (search expected path)))))
                 (metric-request
                   (find "/otlp/v1/metrics" otlp
                         :key (lambda (entry) (getf entry :path))
                         :test (lambda (expected path)
                                 (and (stringp path)
                                      (search expected path))))))
            (is (not (null trace-request)))
            (is (not (null metric-request)))
            (when trace-request
              (let ((body (json-decode (getf trace-request :body))))
                (is (json-object-p body))
                (is (json-array-p (json-object-get body "resourceSpans")))))
            (when metric-request
              (let ((body (json-decode (getf metric-request :body))))
                (is (json-object-p body))
                (is (json-array-p (json-object-get body "resourceMetrics")))))))))))

;;; Scenario 2: interactive approval prompt executes a guarded shell tool

(test product-acceptance-cli-approval-flow-runs-guarded-bash
  (pa-with-env ("AILISP_HARNESS_ACCEPT_KEY" "sk-acceptance-secret")
    (pa-with-temp-dir (directory)
      (let* ((workspace (merge-pathnames "workspace/" directory))
             (sessions (merge-pathnames "sessions/" directory))
             (profile-file (merge-pathnames "profile.sexp" directory))
             (state (make-pa-mock-state :mode :shell)))
        (ensure-directories-exist workspace)
        (ensure-directories-exist sessions)
        (with-mock-server (server (lambda (request stream)
                                    (pa-mock-respond state request stream)))
          (pa-write-profile
           profile-file
           (pa-profile-plist workspace sessions (pa-provider-config server)
                             :approval-policy :ask))
          (multiple-value-bind (code output error)
              (pa-cli-run
               (list "--profile" (namestring profile-file)
                     "run" "--session-id" "accept-approval"
                     "Run the guarded shell command.")
               :input (make-string-input-stream (format nil "y~%"))
               :interactive-p t)
            (is (zerop code) "approval run failed: ~A" error)
            (is (string= "Approval flow complete."
                         (string-right-trim '(#\Newline #\Return) output)))
            (let ((lower-error (string-downcase error)))
              (is (search "[approval] tool=bash" lower-error))
              (is (search "approved tool=bash" lower-error)))
            (is (string= "approved"
                         (pa-read-text
                          (merge-pathnames "approved.txt" workspace))))))))))

;;; Scenario 3: profile-driven MCP stdio integration through the agent loop

(test product-acceptance-cli-mcp-profile-tool-loop
  (pa-with-env ("AILISP_HARNESS_ACCEPT_KEY" "sk-acceptance-secret")
    (pa-with-temp-dir (directory)
      (let* ((workspace (merge-pathnames "workspace/" directory))
             (sessions (merge-pathnames "sessions/" directory))
             (profile-file (merge-pathnames "profile.sexp" directory))
             (state (make-pa-mock-state :mode :mcp)))
        (ensure-directories-exist workspace)
        (ensure-directories-exist sessions)
        (with-mock-server (server (lambda (request stream)
                                    (pa-mock-respond state request stream)))
          (pa-write-profile
           profile-file
           (pa-profile-plist
            workspace sessions (pa-provider-config server)
            :mcp-servers (list (pa-mcp-config-plist :id "mock"))))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "run" "--json" "--session-id" "accept-mcp"
                                "Analyze AAPL with MCP data."))
            (is (zerop code) "MCP run failed: ~A" error)
            (let ((finished (find "run.finished" (pa-json-lines output)
                                  :key #'pa-event-type
                                  :test #'string=)))
              (is (string= "MCP analysis complete."
                           (pa-json-path finished "data" "final_message")))))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "sessions" "export" "accept-mcp"
                                "--format" "markdown"))
            (is (zerop code) "MCP session export failed: ~A" error)
            (is (search "MCP__MOCK__ECHO" output))
            (is (search "echo: AAPL" output)))
          (multiple-value-bind (code output error)
              (pa-cli-run (list "--profile" (namestring profile-file)
                                "diagnostics" "report"))
            (is (zerop code) "MCP diagnostics failed: ~A" error)
            (is (search ":MCP" output))
            (is (search ":READY" output))
            (is (search ":STATUS" output))))))))
