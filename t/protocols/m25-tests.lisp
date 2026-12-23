(in-package #:ailh-tests)

(in-suite :ailh-protocols-m25)

(defun m25-json-request-line (id method &optional params params-supplied-p)
  (json-rpc-encode-line
   (make-json-rpc-request id method params params-supplied-p)))

(defun m25-json-notification-line (method &optional params params-supplied-p)
  (json-rpc-encode-line
   (make-json-rpc-notification method params params-supplied-p)))

(defun m25-lines (&rest lines)
  (format nil "~{~A~%~}" lines))

(defun m25-response-by-id (json-messages id)
  (find id json-messages
        :key (lambda (message)
               (when (json-object-has-key-p message "id")
                 (json-object-get message "id")))
        :test #'equal))

(defun m25-session-updates (json-messages)
  (remove-if-not
   (lambda (message)
     (and (json-object-p message)
          (json-object-has-key-p message "method")
          (equal (json-object-get message "method") "session/update")))
   json-messages))

(defun m25-update-texts (updates)
  (mapcar (lambda (message)
            (let* ((params (json-object-get message "params"))
                   (update (json-object-get params "update"))
                   (content (json-object-get update "content")))
              (and (json-object-p content)
                   (json-object-get content "text"))))
          updates))

(defun m25-update-kind (message)
  (let* ((params (json-object-get message "params"))
         (update (json-object-get params "update")))
    (json-object-get update "sessionUpdate")))

(defun m25-error-code (response)
  (let ((error (json-object-get response "error")))
    (and (json-object-p error)
         (json-object-get error "code"))))

(defun m25-error-data (response)
  (let ((error (json-object-get response "error")))
    (and (json-object-p error)
         (json-object-get error "data"))))

(test m25-json-rpc-codec-conversion-and-minimal-client
  (let* ((params (make-json-object
                  (list (cons "session_id" "s1")
                        (cons "flag" t)
                        (cons "items" (make-json-array
                                       (list "a" "b"))))))
         (request (make-json-rpc-request "req-1" "session/prompt" params t))
         (decoded (json-decode (json-rpc-encode-line request)))
         (parsed (parse-json-rpc-message decoded)))
    (is (eq :request (json-rpc-message-kind parsed)))
    (is (equal "req-1" (json-rpc-message-id parsed)))
    (is (equal "session/prompt" (json-rpc-message-method parsed)))
    (is (json-object-p (json-rpc-message-params parsed)))
    (let ((plist (json-to-protocol-data (json-rpc-message-params parsed))))
      (is (equal "s1" (getf plist :session-id)))
      (is (eq t (getf plist :flag)))
      (is (equal '("a" "b") (getf plist :items))))
    (let* ((converted (protocol-data-to-json
                       (list :ok t :methods '(:ping :session/create)
                             :session-id "s1")))
           (encoded (json-decode (json-encode converted))))
      (is (eq :true (json-object-get encoded "ok")))
      (is (equal "s1" (json-object-get encoded "session_id")))
      (is (equal '("ping" "session/create")
                 (json-array-items (json-object-get encoded "methods"))))))
  (let ((notification (make-json-rpc-notification
                       "session/update"
                       (make-json-object (list (cons "x" 1))) t)))
    (let ((parsed (parse-json-rpc-message (json-decode (json-encode notification)))))
      (is (eq :notification (json-rpc-message-kind parsed)))
      (is (null (json-rpc-message-id parsed)))
      (is (equal "session/update" (json-rpc-message-method parsed)))))
  (signals json-rpc-parse-error
    (json-rpc-read-message (make-string-input-stream "{not-json~%}")))
  (signals json-rpc-invalid-request
    (parse-json-rpc-message (json-decode "{\"jsonrpc\":\"1.0\",\"id\":\"1\",\"method\":\"ping\"}")))
  (signals json-rpc-invalid-request
    (parse-json-rpc-message (json-decode "{\"jsonrpc\":\"2.0\",\"id\":\"1\"}")))
  (let* ((response-message
           (make-json-rpc-result "1" (make-json-object (list (cons "ok" t)))))
         (error-object
           (condition-to-json-rpc-error
            (make-condition 'protocol-control-error
                            :method :session/get
                            :control-code :not-found
                            :control-message "No such session."
                            :details (list :id "missing"))
            "2")))
    (is (eq :response (json-rpc-message-kind
                       (parse-json-rpc-message (json-decode (json-encode response-message))))))
    (is (= -32004 (m25-error-code (json-decode (json-encode error-object)))))
    (is (equal "not-found"
               (json-object-get
                (json-object-get
                 (json-object-get (json-decode (json-encode error-object)) "error")
                 "data")
                "control_code")))
    ;; Minimal client reads through notifications to the matching response.
    (let* ((server-output
             (format nil "~A~%~A~%~A~%"
                     (json-encode
                      (make-json-rpc-notification
                       "session/update"
                       (make-json-object (list (cons "seq" 1))) t))
                     (json-encode
                      (make-json-rpc-result
                       "client-1"
                       (make-json-object (list (cons "ok" t)))))
                     (json-encode
                      (make-json-rpc-error "client-2" -32601 "Method not found."))))
           (client (make-json-rpc-client
                    :input (make-string-input-stream server-output)
                    :output (make-string-output-stream)))
           (response (json-rpc-client-read-response client "client-1")))
      (is (not (null response)))
      (is (eq :true (json-object-get (json-rpc-message-result response) "ok")))
      (is (= 1 (length (json-rpc-client-notifications client))))
      (let ((error-condition
              (handler-case
                  (progn (json-rpc-client-read-response client "client-2") nil)
                (json-rpc-error (condition) condition))))
        (is (not (null error-condition)))
        (is (= -32601 (json-rpc-error-code error-condition)))))))

(test m25-sdk-jsonrpc-stdio-endpoint-and-cli-smoke
  (m21-with-temp-dir (workspace)
    (let* ((provider (make-fake-provider
                      :id :fake
                      :responses (list "hello sdk")))
           (host nil)
           (runtime nil)
           (context nil))
      (multiple-value-setq (host runtime context)
        (m21-make-runtime-host provider :workspace-root workspace))
      (setf context nil)
      (unwind-protect
           (progn
             (let* ((server (make-sdk-server :host host))
                    (input
                      (m25-lines
                       (m25-json-request-line "1" "initialize" (make-json-object nil) t)
                       (m25-json-request-line
                        "2" "control/call"
                        (make-json-object
                         (list (cons "method" "session/create")
                               (cons "params"
                                     (make-json-object
                                      (list (cons "id" "sdk-session"))))))
                        t)
                       (m25-json-request-line
                        "3" "session/list" (make-json-object nil) t)
                       (m25-json-request-line
                        "4" "ping" (make-json-object nil) t)
                       (m25-json-request-line
                        "5" "bogus/method" (make-json-object nil) t)
                       (m25-json-request-line
                        "6" "control/call" (make-json-object nil) t)
                       (m25-json-request-line
                        "7" "control/call"
                        (make-json-object
                         (list (cons "method" "session/get")
                               (cons "params"
                                     (make-json-object
                                      (list (cons "id" "missing"))))))
                        t)
                       "{bad-json"
                       (m25-json-request-line
                        "8" "initialize" (make-json-object nil) t)))
                    (output (make-string-output-stream)))
               (sdk-serve-stream server
                                 :input (make-string-input-stream input)
                                 :output output)
               (let* ((messages (m22-json-lines (get-output-stream-string output)))
                      (init (m25-response-by-id messages "1"))
                      (created (m25-response-by-id messages "2"))
                      (listed (m25-response-by-id messages "3"))
                      (pong (m25-response-by-id messages "4"))
                      (unknown (m25-response-by-id messages "5"))
                      (invalid (m25-response-by-id messages "6"))
                      (missing (m25-response-by-id messages "7"))
                      (parse-error (find-if
                                    (lambda (message)
                                      (and (json-object-has-key-p message "error")
                                           (eq :null (json-object-get message "id"))))
                                    messages))
                      (final (m25-response-by-id messages "8")))
                 (is (not (null init)))
                 (is (= 1 (json-object-get (json-object-get init "result")
                                           "protocolVersion")))
                 (let ((server-info
                         (json-object-get
                          (json-object-get init "result") "serverInfo")))
                   (is (equal "ailisp-harness"
                              (json-object-get server-info "name")))
                   (is (equal ailh-kernel:+ailisp-harness-version+
                              (json-object-get server-info "version")))
                   (is (equal ailh-kernel:+ailisp-harness-commit+
                              (json-object-get server-info "commit")))
                   (is (not (json-object-has-key-p server-info "release"))))
                 (is (not (null created)))
                 (is (equal "sdk-session"
                            (json-object-get (json-object-get created "result") "id")))
                 (is (not (null listed)))
                 (is (json-array-p (json-object-get listed "result")))
                 (is (eq :true (json-object-get (json-object-get pong "result") "pong")))
                 (is (= -32601 (m25-error-code unknown)))
                 (is (= -32602 (m25-error-code invalid)))
                 (is (= -32004 (m25-error-code missing)))
                 (is (search "not-found"
                             (or (json-object-get
                                  (json-object-get (json-object-get missing "error") "data")
                                  "control_code")
                                 "")))
                 (is (not (null parse-error)))
                 (is (= -32700 (m25-error-code parse-error)))
                 (is (not (null final)))))
             ;; CLI `serve sdk` smoke through the in-process CLI harness.
             (let* ((profile (m21-make-profile provider :workspace-root workspace))
                    (input
                      (m25-lines
                       (m25-json-request-line "1" "initialize" (make-json-object nil) t)
                       (m25-json-request-line
                        "2" "control/call"
                        (make-json-object
                         (list (cons "method" "session/create")
                               (cons "params"
                                     (make-json-object
                                      (list (cons "id" "cli-sdk-session"))))))
                        t))))
               (multiple-value-bind (code output error)
                   (m21-cli-run '("serve" "sdk")
                                :profile profile
                                :input (make-string-input-stream input))
                 (declare (ignore error))
                 (is (zerop code))
                 (let* ((messages (m22-json-lines output))
                        (init (m25-response-by-id messages "1"))
                        (created (m25-response-by-id messages "2")))
                   (is (not (null init)))
                   (is (equal "cli-sdk-session"
                              (json-object-get (json-object-get created "result") "id")))))))
        (ignore-errors (runtime-close runtime))))))

(test m25-acp-stdio-server-prompt-streaming-load-and-errors
  (m21-with-temp-dir (workspace)
    (let* ((provider
             (make-fake-provider
              :id :fake
              :stream-responses
              (list (list :deltas '("Hello " "ACP")
                          :finish-reason :stop
                          :usage '(:prompt-tokens 6
                                   :completion-tokens 2
                                   :total-tokens 8)))))
           (host nil)
           (runtime nil)
           (context nil))
      (multiple-value-setq (host runtime context)
        (m21-make-runtime-host provider :workspace-root workspace))
      (setf context nil)
      (unwind-protect
           (progn
             (let* ((server (make-acp-server :host host
                                             :provider-id :fake
                                             :model "fake-model"
                                             :max-turns 4))
                    (input
                      (m25-lines
                       (m25-json-request-line "1" "initialize" (make-json-object nil) t)
                       (m25-json-request-line
                        "2" "session/new"
                        (make-json-object
                         (list (cons "cwd" (namestring workspace))
                               (cons "mcpServers" (make-json-array nil))))
                        t)
                       (m25-json-request-line
                        "3" "session/prompt"
                        (make-json-object
                         (list
                          (cons "sessionId" "acp-session-1")
                          (cons "prompt"
                                (make-json-array
                                 (list (make-json-object
                                        (list (cons "type" "text")
                                              (cons "text" "hello"))))))))
                        t)
                       (m25-json-request-line
                        "4" "session/new"
                        (make-json-object
                         (list (cons "cwd" (namestring workspace))
                               (cons "mcpServers"
                                     (make-json-array
                                      (list (make-json-object
                                             (list (cons "name" "remote"))))))))
                        t)
                       (m25-json-request-line
                        "5" "bogus/method" (make-json-object nil) t)
                       (m25-json-request-line
                        "6" "session/prompt"
                        (make-json-object
                         (list
                          (cons "sessionId" "missing-session")
                          (cons "prompt"
                                (make-json-array
                                 (list (make-json-object
                                        (list (cons "type" "text")
                                              (cons "text" "hello"))))))))
                        t)))
                    (output (make-string-output-stream)))
               (acp-serve-stream server
                                 :input (make-string-input-stream input)
                                 :output output)
               (let* ((messages (m22-json-lines (get-output-stream-string output)))
                      (init (m25-response-by-id messages "1"))
                      (created (m25-response-by-id messages "2"))
                      (prompt (m25-response-by-id messages "3"))
                      (updates (m25-session-updates messages))
                      (texts (remove nil (m25-update-texts updates))))
                 (is (not (null init)))
                 (is (= 1 (json-object-get (json-object-get init "result")
                                           "protocolVersion")))
                 (is (eq :true
                            (json-object-get
                             (json-object-get
                              (json-object-get init "result") "agentCapabilities")
                             "loadSession")))
                 (let ((agent-info
                         (json-object-get
                          (json-object-get init "result") "agentInfo")))
                   (is (equal "ailisp-harness"
                              (json-object-get agent-info "name")))
                   (is (equal ailh-kernel:+ailisp-harness-version+
                              (json-object-get agent-info "version")))
                   (is (equal ailh-kernel:+ailisp-harness-commit+
                              (json-object-get agent-info "commit")))
                   (is (not (json-object-has-key-p agent-info "release"))))
                 (is (not (null created)))
                 (is (equal "acp-session-1"
                            (json-object-get (json-object-get created "result")
                                             "sessionId")))
                 (is (not (null prompt)))
                 (is (equal "end_turn"
                            (json-object-get (json-object-get prompt "result")
                                             "stopReason")))
                 (is (some (lambda (message)
                             (equal "agent_message_chunk" (m25-update-kind message)))
                           updates))
                 (is (string= "Hello ACP" (apply #'concatenate 'string texts)))
                 (is (= -32602 (m25-error-code (m25-response-by-id messages "4"))))
                 (is (= -32601 (m25-error-code (m25-response-by-id messages "5"))))
                 (is (= -32004 (m25-error-code (m25-response-by-id messages "6"))))
                 (is (equal '("acp-session-1") (acp-server-sessions server))))
               ;; Unregister the ACP agent so another server can session/load.
               (control-host-unregister-agent host "acp-agent-1")
               (let* ((loader (make-acp-server :host host
                                               :provider-id :fake
                                               :model "fake-model"))
                      (output (make-string-output-stream)))
                 (acp-serve-stream
                  loader
                  :input (make-string-input-stream
                          (m25-json-request-line
                           "1" "session/load"
                           (make-json-object
                            (list (cons "sessionId" "acp-session-1")
                                  (cons "cwd" (namestring workspace))
                                  (cons "mcpServers" (make-json-array nil))))
                           t))
                  :output output)
                 (let* ((messages (m22-json-lines (get-output-stream-string output)))
                        (response (m25-response-by-id messages "1"))
                        (updates (m25-session-updates messages))
                        (texts (remove nil (m25-update-texts updates))))
                   (is (json-object-p (json-object-get response "result")))
                   (is (some (lambda (message)
                               (equal "user_message_chunk" (m25-update-kind message)))
                             updates))
                   (is (search "hello" (apply #'concatenate 'string texts)))
                   (is (search "Hello ACP" (apply #'concatenate 'string texts))))))
        (ignore-errors (runtime-close runtime)))))))

(test m25-acp-stdio-server-cancellation
  (m21-with-temp-dir (workspace)
    (let* ((provider
             (make-fake-provider
              :id :slow
              :stream-responses
              (list (list :deltas '("one" "two" "three")
                          :finish-reason :stop
                          :chunk-delay 0.12))))
           (host nil)
           (runtime nil)
           (context nil))
      (multiple-value-setq (host runtime context)
        (m21-make-runtime-host provider :workspace-root workspace))
      (setf context nil)
      (unwind-protect
           (let* ((server (make-acp-server :host host
                                           :provider-id :slow
                                           :model "fake-model"))
                  (output (make-string-output-stream)))
             (acp-serve-stream
              server
              :input (make-string-input-stream
                      (m25-lines
                       (m25-json-request-line "1" "initialize" (make-json-object nil) t)
                       (m25-json-request-line
                        "2" "session/new"
                        (make-json-object
                         (list (cons "cwd" (namestring workspace))
                               (cons "mcpServers" (make-json-array nil))))
                        t)
                       (m25-json-request-line
                        "3" "session/prompt"
                        (make-json-object
                         (list
                          (cons "sessionId" "acp-session-1")
                          (cons "prompt"
                                (make-json-array
                                 (list (make-json-object
                                        (list (cons "type" "text")
                                              (cons "text" "cancel me"))))))))
                        t)
                       (m25-json-notification-line
                        "session/cancel"
                        (make-json-object
                         (list (cons "sessionId" "acp-session-1")))
                        t)))
              :output output)
             (let* ((messages (m22-json-lines (get-output-stream-string output)))
                    (prompt (m25-response-by-id messages "3")))
               (is (not (null prompt)))
               (is (equal "cancelled"
                          (json-object-get (json-object-get prompt "result")
                                           "stopReason")))))
        (ignore-errors (runtime-close runtime))))))

(test m25-acp-approval-bridge-and-cli-serve-acp-smoke
  (m21-with-temp-dir (workspace)
    (let* ((provider
             (make-fake-provider
              :id :fake
              :stream-responses
              (list (list :tool-call-deltas
                          (list (list :id "call-1"
                                      :name :bash
                                      :arguments (list :command "printf acp-approval")))
                          :finish-reason :tool-calls)
                    (list :deltas '("approved done")
                          :finish-reason :stop))))
           (host nil)
           (runtime nil)
           (context nil))
      (multiple-value-setq (host runtime context)
        (m21-make-runtime-host provider :workspace-root workspace))
      (setf context nil)
      (unwind-protect
           (let* ((server (make-acp-server :host host
                                           :provider-id :fake
                                           :model "fake-model"
                                           :max-turns 4))
                  (permission-result
                    (json-rpc-encode-line
                     (make-json-rpc-result
                      "acp-client-1"
                      (make-json-object
                       (list (cons "outcome"
                                   (make-json-object
                                    (list (cons "outcome" "selected")
                                          (cons "optionId" "allow_once")))))))))
                  (output (make-string-output-stream)))
             (acp-serve-stream
              server
              :input (make-string-input-stream
                      (m25-lines
                       (m25-json-request-line "1" "initialize" (make-json-object nil) t)
                       (m25-json-request-line
                        "2" "session/new"
                        (make-json-object
                         (list (cons "cwd" (namestring workspace))
                               (cons "mcpServers" (make-json-array nil))))
                        t)
                       (m25-json-request-line
                        "3" "session/prompt"
                        (make-json-object
                         (list
                          (cons "sessionId" "acp-session-1")
                          (cons "prompt"
                                (make-json-array
                                 (list (make-json-object
                                        (list (cons "type" "text")
                                              (cons "text" "run shell"))))))))
                        t)
                       permission-result))
              :output output)
             (let* ((messages (m22-json-lines (get-output-stream-string output)))
                    (permission-request
                      (find-if (lambda (message)
                                 (and (json-object-has-key-p message "method")
                                      (equal (json-object-get message "method")
                                             "session/request_permission")))
                               messages))
                    (prompt (m25-response-by-id messages "3"))
                    (updates (m25-session-updates messages))
                    (update-kinds (mapcar #'m25-update-kind updates))
                    (approvals (control-host-approvals host)))
               (is (not (null permission-request)))
               (is (equal "acp-client-1"
                          (json-object-get permission-request "id")))
               (let* ((params (json-object-get permission-request "params"))
                      (tool-call (json-object-get params "toolCall")))
                 (is (equal "call-1" (json-object-get tool-call "toolCallId")))
                 (is (equal "bash" (json-object-get tool-call "title")))
                 (is (= 2 (length (json-array-items
                                   (json-object-get params "options"))))))
               (is (not (null prompt)))
               (is (equal "end_turn"
                          (json-object-get (json-object-get prompt "result")
                                           "stopReason")))
               (is (member "tool_call" update-kinds :test #'string=))
               (is (member "tool_call_update" update-kinds :test #'string=))
               (is (= 1 (length approvals)))
               (is (eq :approved (getf (first approvals) :status)))
               (is (equal "Approved by ACP client."
                          (getf (first approvals) :reason)))))
        (ignore-errors (runtime-close runtime))))
    ;; CLI `serve acp` smoke through the in-process CLI harness.
    (let* ((provider
             (make-fake-provider
              :id :fake
              :stream-responses
              (list (list :deltas '("cli " "acp")
                          :finish-reason :stop))))
           (profile (m21-make-profile provider :workspace-root workspace))
           (input
             (m25-lines
              (m25-json-request-line "1" "initialize" (make-json-object nil) t)
              (m25-json-request-line
               "2" "session/new"
               (make-json-object
                (list (cons "cwd" (namestring workspace))
                      (cons "mcpServers" (make-json-array nil))))
               t)
              (m25-json-request-line
               "3" "session/prompt"
               (make-json-object
                (list
                 (cons "sessionId" "acp-session-1")
                 (cons "prompt"
                       (make-json-array
                        (list (make-json-object
                               (list (cons "type" "text")
                                     (cons "text" "hello cli acp"))))))))
               t))))
      (multiple-value-bind (code output error)
          (m21-cli-run '("serve" "acp")
                       :profile profile
                       :input (make-string-input-stream input))
        (declare (ignore error))
        (is (zerop code))
        (let* ((messages (m22-json-lines output))
               (prompt (m25-response-by-id messages "3"))
               (updates (m25-session-updates messages))
               (texts (remove nil (m25-update-texts updates))))
          (is (not (null prompt)))
          (is (equal "end_turn"
                     (json-object-get (json-object-get prompt "result")
                                      "stopReason")))
          (is (string= "cli acp" (apply #'concatenate 'string texts))))))))
