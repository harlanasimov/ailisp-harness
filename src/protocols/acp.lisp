(in-package #:ailh-protocols)

;;; Agent Client Protocol (ACP) line-delimited JSON-RPC stdio server

(defclass acp-session ()
  ((id :initarg :id :reader acp-session-id)
   (agent-id :initarg :agent-id :reader acp-session-agent-id)
   (cwd :initarg :cwd :initform nil :reader acp-session-cwd)
   (active-run-id :initform nil :accessor %acp-session-active-run-id))
  (:documentation "ACP session mapped to a control-host session/agent pair."))

(defclass acp-server ()
  ((adapter :initarg :adapter :reader %acp-server-adapter)
   (sessions :initform (make-hash-table :test #'equal) :reader %acp-server-sessions-table)
   (counter :initform 0 :accessor %acp-server-counter)
   (mutex :initform (make-lock :name "acp-server")
          :reader %acp-server-mutex)
   (writer-mutex :initform (make-lock :name "acp-writer")
                 :reader %acp-server-writer-mutex)
   (output :initform nil :accessor %acp-server-output)
   (pending-requests :initform (make-hash-table :test #'equal)
                     :reader %acp-server-pending-requests)
   (early-responses :initform (make-hash-table :test #'equal)
                    :reader %acp-server-early-responses)
   (client-request-counter :initform 0 :accessor %acp-server-client-request-counter)
   (workers :initform '() :accessor %acp-server-workers)
   (closing-p :initform nil :accessor acp-server-closing-p))
  (:documentation "ACP stdio server over the M16 control host."))

(defmacro %with-acp-lock ((server) &body body)
  `(with-lock ((%acp-server-mutex ,server))
     ,@body))

(defmacro %with-acp-writer-lock ((server) &body body)
  `(with-lock ((%acp-server-writer-mutex ,server))
     ,@body))

(defun make-acp-server (&key host service bootstrap-host adapter
                             provider-id model system-prompt (max-turns 24))
  "Create an ACP stdio server backed by HOST, SERVICE, BOOTSTRAP-HOST, or ADAPTER."
  (when (> (count-if #'identity
                     (list host service bootstrap-host adapter))
           1)
    (error 'protocol-adapter-error
           :reason "Specify only one of :HOST, :SERVICE, :BOOTSTRAP-HOST, or :ADAPTER."))
  (unless (or host service bootstrap-host adapter)
    (error 'protocol-adapter-error
           :reason "ACP server requires :HOST, :SERVICE, :BOOTSTRAP-HOST, or :ADAPTER."))
  (make-instance 'acp-server
                 :adapter (or adapter
                              (make-control-adapter
                               :host (unless (or service bootstrap-host) host)
                               :service service
                               :bootstrap-host bootstrap-host
                               :provider-id provider-id
                               :model model
                               :system-prompt system-prompt
                               :max-turns max-turns))))

(defun acp-server-sessions (server)
  "Return the ACP session ids registered in SERVER."
  (check-type server acp-server)
  (%with-acp-lock (server)
    (loop for key being the hash-keys of (%acp-server-sessions-table server)
          collect key)))

(defun %acp-json-object (&rest pairs)
  (make-json-object
   (loop for (key value) on pairs by #'cddr
         collect (cons key value))))

(defun %acp-text-content (text)
  (%acp-json-object "type" "text" "text" text))

(defun %acp-empty-object ()
  (make-json-object nil))

(defun %acp-write (server message)
  (check-type server acp-server)
  (let ((output (%acp-server-output server)))
    (unless output
      (error 'protocol-adapter-error
             :reason "ACP server stream is not initialized; use ACP-SERVE-STREAM."))
    (%with-acp-writer-lock (server)
      (json-rpc-write-message output message)))
  message)

(defun %acp-notify (server method params)
  (%acp-write server (make-json-rpc-notification method params t)))

(defun %acp-send-text-update (server session-id update-type text)
  (%acp-notify
   server
   "session/update"
   (%acp-json-object
    "sessionId" session-id
    "update" (%acp-json-object
              "sessionUpdate" update-type
              "content" (%acp-text-content text)))))

(defun %acp-display-string (value)
  (cond
    ((stringp value) value)
    ((keywordp value) (string-downcase (symbol-name value)))
    ((symbolp value) (string-downcase (symbol-name value)))
    ((null value) "")
    (t (princ-to-string value))))

(defun %acp-tool-call-id (data)
  (or (getf data :tool-call-id)
      (getf data :tool-id)
      (getf data :step)
      "tool-call"))

(defun %acp-send-tool-update (server session-id data status output condition)
  (let ((base (list "sessionId" session-id
                    "update"
                    (if (eq status :started)
                        (%acp-json-object
                         "sessionUpdate" "tool_call"
                         "toolCallId" (%acp-display-string (%acp-tool-call-id data))
                         "title" (%acp-display-string (getf data :tool-id))
                         "kind" "other"
                         "status" "in_progress")
                        (%acp-json-object
                         "sessionUpdate" "tool_call_update"
                         "toolCallId" (%acp-display-string (%acp-tool-call-id data))
                         "status" status
                         "content" (make-json-array
                                    (list
                                     (%acp-json-object
                                      "type" "content"
                                      "content" (%acp-text-content
                                                 (or output condition ""))))))))))
    (%acp-notify server "session/update" (apply #'%acp-json-object base))))

(defun %acp-require-params-object (params context)
  (if (json-object-p params)
      params
      (error 'json-rpc-invalid-params
             :message (format nil "~A requires a JSON object params." context))))

(defun %acp-required-string (object key context)
  (let ((value (json-object-get object key)))
    (unless (and (stringp value) (plusp (length value)))
      (error 'json-rpc-invalid-params
             :message (format nil "~A requires a non-empty string \"~A\"." context key)))
    value))

(defun %acp-optional-string (object key context)
  (when (json-object-has-key-p object key)
    (let ((value (json-object-get object key)))
      (unless (or (null value) (eq value :null) (stringp value))
        (error 'json-rpc-invalid-params
               :message (format nil "~A \"~A\" must be a string." context key)))
      (if (stringp value) value nil))))

(defun %acp-validate-mcp-servers (object context)
  (when (json-object-has-key-p object "mcpServers")
    (let ((servers (json-object-get object "mcpServers")))
      (cond
        ((or (null servers) (eq servers :null)))
        ((json-array-p servers)
         (when (plusp (length (json-array-items servers)))
           (error 'json-rpc-invalid-params
                  :message (format nil "~A ACP mcpServers are not supported; configure MCP servers in the AILisp Harness profile." context))))
        (t
         (error 'json-rpc-invalid-params
                :message (format nil "~A \"mcpServers\" must be a JSON array." context)))))))

(defun %acp-require-agent-defaults (adapter)
  (let ((provider (control-adapter-provider-id adapter))
        (model (control-adapter-model adapter)))
    (unless (and provider model)
      (error 'protocol-adapter-error
             :reason "ACP session creation requires provider-id and model defaults on the adapter/profile."))
    (values provider model)))

(defun %acp-create-agent (server session-id agent-id)
  (let ((adapter (%acp-server-adapter server)))
    (multiple-value-bind (provider model) (%acp-require-agent-defaults adapter)
      (control-adapter-result
       adapter
       :agent/create
       (append (list :id agent-id
                     :provider-id provider
                     :model model
                     :session-id session-id
                     :streaming-p t
                     :max-turns (control-adapter-max-turns adapter))
               (when (control-adapter-system-prompt adapter)
                 (list :system-prompt (control-adapter-system-prompt adapter))))))))

(defun %acp-allocate-session (server)
  (loop
    (let* ((counter (incf (%acp-server-counter server)))
           (session-id (format nil "acp-session-~D" counter))
           (agent-id (format nil "acp-agent-~D" counter)))
      (handler-case
          (progn
            (control-adapter-result (%acp-server-adapter server)
                                    :session/create
                                    (list :id session-id))
            (return (values session-id agent-id)))
        (protocol-control-error (condition)
          (unless (eq (protocol-control-error-code condition) :invalid-request)
            (error condition)))))))

(defun %acp-session-new (server params)
  (let* ((object (%acp-require-params-object params "session/new"))
         (cwd (%acp-optional-string object "cwd" "session/new")))
    (%acp-validate-mcp-servers object "session/new")
    (multiple-value-bind (session-id agent-id) (%acp-allocate-session server)
      (handler-case
          (progn
            (%acp-create-agent server session-id agent-id)
            (let ((session (make-instance 'acp-session
                                          :id session-id
                                          :agent-id agent-id
                                          :cwd cwd)))
              (%with-acp-lock (server)
                (setf (gethash session-id (%acp-server-sessions-table server)) session))
              (%acp-json-object "sessionId" session-id)))
        (error (condition)
          (ailh-kernel:with-best-effort-value (nil)
       (control-adapter-result (%acp-server-adapter server)
                                    :session/delete
                                    (list :id session-id)))
          (error condition))))))

(defun %acp-session-load (server params)
  (let* ((object (%acp-require-params-object params "session/load"))
         (session-id (%acp-required-string object "sessionId" "session/load"))
         (cwd (%acp-optional-string object "cwd" "session/load")))
    (%acp-validate-mcp-servers object "session/load")
    (if (%with-acp-lock (server)
          (gethash session-id (%acp-server-sessions-table server)))
        (%acp-empty-object)
        (let* ((detail (control-adapter-result (%acp-server-adapter server)
                                               :session/resume
                                               (list :id session-id)))
               (agent-id (format nil "acp-load-~A" session-id))
               (messages (getf detail :messages)))
          (%acp-create-agent server session-id agent-id)
          (let ((session (make-instance 'acp-session
                                        :id session-id
                                        :agent-id agent-id
                                        :cwd cwd)))
            (%with-acp-lock (server)
              (setf (gethash session-id (%acp-server-sessions-table server)) session))
            (dolist (message messages)
              (let ((role (getf message :role))
                    (content (getf message :content)))
                (when (and (stringp content) (plusp (length content)))
                  (cond
                    ((eq role :assistant)
                     (%acp-send-text-update server session-id
                                            "agent_message_chunk" content))
                    ((eq role :user)
                     (%acp-send-text-update server session-id
                                            "user_message_chunk" content))))))
            (%acp-empty-object))))))
(defun %acp-prompt-text (params)
  (let* ((object (%acp-require-params-object params "session/prompt"))
         (items (json-object-get object "prompt")))
    (unless (and (json-array-p items) (plusp (length (json-array-items items))))
      (error 'json-rpc-invalid-params
             :message "session/prompt requires a non-empty \"prompt\" array."))
    (let ((texts '()))
      (dolist (item (json-array-items items))
        (unless (json-object-p item)
          (error 'json-rpc-invalid-params
                 :message "session/prompt items must be JSON objects."))
        (let ((type (json-object-get item "type"))
              (text (json-object-get item "text")))
          (unless (and (stringp type) (string= type "text"))
            (error 'json-rpc-invalid-params
                   :message "Only text prompt content is supported by this ACP adapter."))
          (unless (stringp text)
            (error 'json-rpc-invalid-params
                   :message "Text prompt content requires a string \"text\"."))
          (push text texts)))
      (let ((text (format nil "~{~A~^~%~}" (nreverse texts))))
        (when (zerop (length text))
          (error 'json-rpc-invalid-params
                 :message "session/prompt requires non-empty text content."))
        text))))

(defun %acp-session-for-id (server session-id)
  (%with-acp-lock (server)
    (or (gethash session-id (%acp-server-sessions-table server))
        (error 'json-rpc-error
               :code +json-rpc-not-found-code+
               :message (format nil "Unknown ACP session ~S." session-id)))))

(defun %acp-request-client (server method params)
  (let ((id (format nil "acp-client-~D"
                    (incf (%acp-server-client-request-counter server))))
        (early nil))
    (%with-acp-lock (server)
      (multiple-value-bind (value present)
          (gethash id (%acp-server-early-responses server))
        (when present
          (remhash id (%acp-server-early-responses server))
          (setf early value)))
      (setf (gethash id (%acp-server-pending-requests server))
            (or early :pending)))
    (%acp-write server (make-json-rpc-request id method params t))
    (loop
      (let ((response :pending))
        (%with-acp-lock (server)
          (let ((value (gethash id (%acp-server-pending-requests server))))
            (unless (eq value :pending)
              (setf response value)
              (remhash id (%acp-server-pending-requests server)))))
        (unless (eq response :pending)
          (return response))
        (when (acp-server-closing-p server)
          (%with-acp-lock (server)
            (remhash id (%acp-server-pending-requests server)))
          (return nil)))
      (platform-sleep 0.01))))

(defun %acp-deliver-client-response (server message)
  (let ((id (json-rpc-message-id message)))
    (%with-acp-lock (server)
      (multiple-value-bind (value present)
          (gethash id (%acp-server-pending-requests server))
        (declare (ignore value))
        (if present
            (setf (gethash id (%acp-server-pending-requests server)) message)
            (setf (gethash id (%acp-server-early-responses server)) message))))))

(defun %acp-handle-approval (server session data)
  (let* ((request-id (getf data :request-id))
         (tool-call-id (%acp-display-string (%acp-tool-call-id data)))
         (tool-id (%acp-display-string (getf data :tool-id)))
         (params
           (%acp-json-object
            "sessionId" (acp-session-id session)
            "toolCall"
            (%acp-json-object
             "toolCallId" tool-call-id
             "title" tool-id
             "kind" "other"
             "status" "pending")
            "options"
            (make-json-array
             (list (%acp-json-object
                    "optionId" "allow_once"
                    "name" "Allow once"
                    "kind" "allow_once")
                   (%acp-json-object
                    "optionId" "reject_once"
                    "name" "Reject"
                    "kind" "reject_once")))))
         (response (%acp-request-client server "session/request_permission" params))
         (approved nil)
         (reason "Denied by ACP client."))
    (when response
      (unless (json-rpc-message-error response)
        (let* ((result (json-rpc-message-result response))
               (outcome (and (json-object-p result)
                             (json-object-get result "outcome")))
               (outcome-kind (and (json-object-p outcome)
                                  (json-object-get outcome "outcome")))
               (option-id (and (json-object-p outcome)
                               (json-object-get outcome "optionId"))))
          (when (and (stringp outcome-kind)
                     (string= outcome-kind "selected")
                     (stringp option-id)
                     (member option-id
                             '("allow_once" "allow_always" "allow_session")
                             :test #'string=))
            (setf approved t
                  reason "Approved by ACP client.")))))
    (when (stringp request-id)
      (ailh-kernel:with-best-effort-value (nil)
       (control-adapter-result (%acp-server-adapter server)
                                :approval/decide
                                (list :request-id request-id
                                      :approved approved
                                      :reason reason))))))

(defun %acp-handle-question (server data)
  (let ((request-id (getf data :request-id)))
    (when (stringp request-id)
      (ailh-kernel:with-best-effort-value (nil)
       (control-adapter-result
         (%acp-server-adapter server)
         :question/answer
         (list :request-id request-id
               :answer "[acp] interactive questions are not supported by this transport."))))))

(defun %acp-tool-finished-status (type)
  (case type
    (:tool.finished "completed")
    (otherwise "failed")))

(defun %acp-prompt-worker (server session run-id cursor request-id)
  (let ((adapter (%acp-server-adapter server))
        (session-id (acp-session-id session))
        (saw-assistant nil)
        (finished nil))
    (handler-case
        (progn
          (loop while (not finished)
                do (let* ((batch (control-adapter-follow adapter :after cursor :limit 128))
                          (events (getf batch :events)))
                     (setf cursor (getf batch :cursor))
                     (dolist (event events)
                       (let ((type (getf event :type))
                             (data (getf event :data)))
                         (cond
                           ((eq type :assistant.delta)
                            (let ((kind (getf data :kind))
                                  (text (getf data :text)))
                              (when (and (stringp text) (plusp (length text)))
                                (cond
                                  ((eq kind :text-delta)
                                   (setf saw-assistant t)
                                   (%acp-send-text-update
                                    server session-id "agent_message_chunk" text))
                                  ((eq kind :reasoning-delta)
                                   (%acp-send-text-update
                                    server session-id "agent_thought_chunk" text))))))
                           ((eq type :tool.started)
                            (%acp-send-tool-update server session-id data :started nil nil))
                           ((member type '(:tool.finished :tool.failed :tool.denied) :test #'eq)
                            (%acp-send-tool-update
                             server session-id data
                             (%acp-tool-finished-status type)
                             (getf data :output-preview)
                             (getf data :condition)))
                           ((eq type :approval.requested)
                            (%acp-handle-approval server session data))
                           ((eq type :question.requested)
                            (%acp-handle-question server data))
                           ((and (eq type :run.finished)
                                 (equal (getf data :run-id) run-id))
                            (setf finished data)))))
                     (unless finished (platform-sleep 0.01))))
          (let* ((status (getf finished :status))
                 (stop (getf finished :stop-reason))
                 (final (getf finished :final-message))
                 (condition-text (getf finished :condition)))
            (setf (%acp-session-active-run-id session) nil)
            (cond
              ((eq status :error)
               (%acp-write
                server
                (make-json-rpc-error request-id
                                     +json-rpc-server-error-code+
                                     (or condition-text "Agent run failed.")
                                     :data (list :status status
                                                 :stop-reason stop))))
              (t
               (when (and (not saw-assistant) (stringp final) (plusp (length final)))
                 (%acp-send-text-update server session-id
                                        "agent_message_chunk" final))
               (let ((stop-reason
                       (cond
                         ((eq status :cancelled) "cancelled")
                         ((member stop '(:max-turns :max-turn-requests) :test #'eq)
                          "max_turn_requests")
                         (t "end_turn"))))
                 (%acp-write
                  server
                  (make-json-rpc-result
                   request-id
                   (%acp-json-object "stopReason" stop-reason))))))))
      (error (condition)
        (setf (%acp-session-active-run-id session) nil)
        (%acp-write server (condition-to-json-rpc-error condition request-id))))))

(defun %acp-start-prompt-worker (server session run-id cursor request-id)
  (let ((launch (lambda ()
                  (%acp-prompt-worker server session run-id cursor request-id))))
    (if (platform-threading-supported-p)
        (let ((thread (spawn-thread launch
                                    :name (format nil "acp-prompt-~A" run-id))))
          (%with-acp-lock (server)
            (push thread (%acp-server-workers server)))
          thread)
        (progn (funcall launch) nil))))

(defun %acp-session-prompt (server message params)
  (let* ((object (%acp-require-params-object params "session/prompt"))
         (session-id (%acp-required-string object "sessionId" "session/prompt"))
         (session (%acp-session-for-id server session-id))
         (prompt (%acp-prompt-text params))
         (adapter (%acp-server-adapter server))
         (cursor (control-adapter-current-cursor adapter))
         (started (control-adapter-result
                   adapter
                   :agent/prompt
                   (list :agent-id (acp-session-agent-id session)
                         :prompt prompt
                         :wait nil)))
         (run-id (getf started :run-id)))
    (unless (and (stringp run-id) (plusp (length run-id)))
      (error 'protocol-control-error
             :method :agent/prompt
             :control-code :failed
             :control-message "Control host did not return a run id."
             :details nil))
    (setf (%acp-session-active-run-id session) run-id)
    (%acp-start-prompt-worker server session run-id cursor
                              (json-rpc-message-id message))
    :no-response))

(defun %acp-initialize-result ()
  (%acp-json-object
   "protocolVersion" 1
   "agentCapabilities"
   (%acp-json-object
    "loadSession" t
    "promptCapabilities"
    (%acp-json-object
     "image" :false
     "audio" :false
     "embeddedContext" :false)
    "mcpCapabilities"
    (%acp-json-object
     "http" :false
     "sse" :false))
   "authMethods" (make-json-array nil)
   "agentInfo"
   (%acp-json-object
    "name" "ailisp-harness"
    "title" "AILisp Harness"
    "version" +ailisp-harness-version+
    "commit" +ailisp-harness-commit+)))

(defun %acp-handle-request (server message)
  (let ((method (json-rpc-message-method message))
        (params (json-rpc-message-params message))
        (id (json-rpc-message-id message)))
    (cond
      ((string= method "initialize")
       (make-json-rpc-result id (%acp-initialize-result)))
      ((string= method "session/new")
       (make-json-rpc-result id (%acp-session-new server params)))
      ((string= method "session/load")
       (make-json-rpc-result id (%acp-session-load server params)))
      ((string= method "session/prompt")
       (%acp-session-prompt server message params))
      ((string= method "session/cancel")
       (let* ((object (%acp-require-params-object params "session/cancel"))
              (session-id (%acp-required-string object "sessionId" "session/cancel"))
              (session (%acp-session-for-id server session-id)))
         (ailh-kernel:with-cleanup-errors-ignored
       (control-adapter-result (%acp-server-adapter server)
                                   :agent/cancel
                                   (list :agent-id (acp-session-agent-id session)
                                         :reason "Cancelled by ACP client.")))
         (make-json-rpc-result id (%acp-empty-object))))
      (t
       (error 'json-rpc-method-not-found
              :message (format nil "Unknown ACP JSON-RPC method ~S." method))))))

(defun %acp-handle-notification (server message)
  (let ((method (json-rpc-message-method message))
        (params (json-rpc-message-params message)))
    (cond
      ((string= method "session/cancel")
       (let* ((object (and (json-object-p params) params))
              (session-id (and object (json-object-get object "sessionId")))
              (session (and (stringp session-id)
                            (%with-acp-lock (server)
                              (gethash session-id (%acp-server-sessions-table server))))))
         (when session
           (ailh-kernel:with-cleanup-errors-ignored
       (control-adapter-result (%acp-server-adapter server)
                                     :agent/cancel
                                     (list :agent-id (acp-session-agent-id session)
                                           :reason "Cancelled by ACP client."))))))
      (t nil))))

(defun acp-handle-line (server line)
  "Handle one ACP JSON-RPC line for SERVER.

Returns a JSON response object, :NO-RESPONSE, or signals nothing (errors are
converted to JSON-RPC error responses)."
  (check-type server acp-server)
  (handler-case
      (let* ((decoded
               (handler-case (json-decode line)
                 (invalid-json (condition)
                   (error 'json-rpc-parse-error
                          :message (format nil "Malformed JSON: ~A"
                                           (or (json-error-message condition)
                                               "parse error"))
                          :data (list :position (json-error-position condition))))))
             (message (parse-json-rpc-message decoded)))
        (case (json-rpc-message-kind message)
          (:request
           (handler-case
               (%acp-handle-request server message)
             (error (condition)
               (condition-to-json-rpc-error condition (json-rpc-message-id message)))))
          (:notification
           (handler-case
               (%acp-handle-notification server message)
             (error () nil))
           :no-response)
          (:response
           (%acp-deliver-client-response server message)
           :no-response)))
    (json-rpc-error (condition)
      (condition-to-json-rpc-error condition :null))
    (error (condition)
      (condition-to-json-rpc-error condition :null))))

(defun %acp-close-and-join (server)
  (%with-acp-lock (server)
    (setf (acp-server-closing-p server) t))
  (let ((workers (%with-acp-lock (server)
                   (copy-list (%acp-server-workers server)))))
    (dolist (thread workers)
      (when (and thread (thread-alive-p thread))
        (ailh-kernel:with-cleanup-errors-ignored
       (join-thread thread))))
    nil)
  (%with-acp-lock (server)
    (setf (%acp-server-workers server) '()))
  nil)

(defun acp-serve-stream (server &key (input *standard-input*) (output *standard-output*))
  "Serve ACP line-delimited JSON-RPC requests for SERVER from INPUT to OUTPUT."
  (check-type server acp-server)
  (setf (%acp-server-output server) output)
  (unwind-protect
       (loop
         (let ((line (read-line input nil :eof)))
           (when (eq line :eof)
             (return nil))
           (unless (string= (string-trim '(#\Space #\Tab #\Return) line) "")
             (let ((response (acp-handle-line server line)))
               (unless (eq response :no-response)
                 (%acp-write server response))))))
    (%acp-close-and-join server)))
