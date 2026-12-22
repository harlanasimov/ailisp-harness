(in-package #:ailh-integrations)

(defclass mcp-client ()
  ((config :initarg :config :reader %mcp-client-config)
   (http-transport :initarg :http-transport :initform nil
                   :accessor %mcp-client-http-transport)
   (process :initarg :process :initform nil :accessor %mcp-client-process)
   (closed-p :initform nil :accessor %mcp-client-closed-p)
   (initialized-p :initform nil :accessor %mcp-client-initialized-p-slot)
   (protocol-version :initform nil :accessor mcp-client-protocol-version)
   (server-info :initform nil :accessor mcp-client-server-info)
   (capabilities :initform nil :accessor mcp-client-capabilities)
   (instructions :initform nil :accessor mcp-client-instructions)
   (next-id :initform 0 :accessor %mcp-client-next-id)
   (mutex :initform (make-lock :name "mcp-client") :accessor %mcp-client-mutex)
   (tools :initform '() :accessor %mcp-client-tools-cache)
   (authorization-provider :initarg :authorization-provider
                           :initform nil
                           :accessor %mcp-client-authorization-provider)
   (roots :initarg :roots :initform '() :accessor %mcp-client-roots-slot)
   (notifications :initform '() :accessor %mcp-client-notification-queue)
   (sampling-handler :initarg :sampling-handler
                     :initform nil
                     :reader %mcp-client-sampling-handler)
   (elicitation-handler :initarg :elicitation-handler
                        :initform nil
                        :reader %mcp-client-elicitation-handler))
  (:documentation "MCP JSON-RPC client over stdio line framing or Streamable HTTP."))

(defun make-mcp-client (config &key http-transport sampling-handler
                                   elicitation-handler authorization-provider
                                   getenv)
  "Create an MCP-CLIENT for CONFIG with optional transport, capability handlers, and auth."
  (check-type config mcp-server-config)
  (when (and http-transport (not (typep http-transport 'http-transport)))
    (error 'invalid-integration-config
           :reason "MCP :HTTP-TRANSPORT must be NIL or an HTTP-TRANSPORT."))
  (when (and sampling-handler (not (functionp sampling-handler)))
    (error 'invalid-integration-config
           :reason "MCP :SAMPLING-HANDLER must be NIL or a function."))
  (when (and elicitation-handler (not (functionp elicitation-handler)))
    (error 'invalid-integration-config
           :reason "MCP :ELICITATION-HANDLER must be NIL or a function."))
  (when (and getenv (not (functionp getenv)))
    (error 'invalid-integration-config
           :reason "MCP :GETENV must be NIL or a function."))
  (when (and authorization-provider
             (not (typep authorization-provider 'mcp-authorization-provider)))
    (error 'invalid-integration-config
           :reason "MCP :AUTHORIZATION-PROVIDER must be NIL or an MCP-AUTHORIZATION-PROVIDER."))
  (let ((provider (or authorization-provider
                      (and (mcp-server-config-authorization config)
                           (make-mcp-authorization-provider
                            (mcp-server-config-authorization config)
                            :server-id (mcp-server-config-id config)
                            :http-transport http-transport
                            :getenv getenv)))))
    (make-instance 'mcp-client
                   :config config
                   :http-transport http-transport
                   :authorization-provider provider
                   :roots (copy-tree (mcp-server-config-roots config))
                   :sampling-handler sampling-handler
                   :elicitation-handler elicitation-handler)))

(defun mcp-client-initialized-p (client)
  "Return true when MCP CLIENT completed initialization."
  (check-type client mcp-client)
  (%mcp-client-initialized-p-slot client))

(defun %mcp-server-id (client)
  (mcp-server-config-id (%mcp-client-config client)))

(defmacro %with-mcp-client-lock ((client) &body body)
  `(with-lock ((%mcp-client-mutex ,client))
     ,@body))

(defmacro %with-mcp-errors ((client) &body body)
  `(handler-case
       (progn ,@body)
     (mcp-error (condition) (error condition))
     (mcp-timeout (condition) (error condition))
     (mcp-cancelled (condition) (error condition))
     (mcp-payload-too-large (condition) (error condition))
     (integration-payload-too-large (condition)
       (error 'mcp-payload-too-large
              :reason (integration-error-reason condition)))
     (integration-timeout (condition)
       (error 'mcp-timeout
              :reason (integration-error-reason condition)))
     (integration-cancelled (condition)
       (error 'mcp-cancelled
              :reason (integration-error-reason condition)))
     (data-validation-error (condition)
       (error 'mcp-protocol-error
              :server-id (%mcp-server-id ,client)
              :reason (integration-error-reason condition)))
     (integration-error (condition)
       (error 'mcp-transport-error
              :server-id (%mcp-server-id ,client)
              :reason (integration-error-reason condition)))
     (error (condition)
       (error 'mcp-transport-error
              :server-id (%mcp-server-id ,client)
              :reason (princ-to-string condition)))))

(defun mcp-client-close (client)
  "Close CLIENT's transport and terminate any child process."
  (check-type client mcp-client)
  (when (%mcp-client-process client)
    (integration-process-close (%mcp-client-process client))
    (setf (%mcp-client-process client) nil))
  (setf (%mcp-client-closed-p client) t
        (%mcp-client-initialized-p-slot client) nil)
  client)

(defun mcp-client-connect (client)
  "Establish the configured transport for CLIENT (stdio process or HTTP)."
  (check-type client mcp-client)
  (when (%mcp-client-closed-p client)
    (error 'mcp-transport-error
           :server-id (%mcp-server-id client)
           :reason "MCP client is closed."))
  (let ((config (%mcp-client-config client)))
    (ecase (mcp-server-config-transport config)
      (:stdio
       (unless (%mcp-client-process client)
         (handler-case
             (setf (%mcp-client-process client)
                   (start-integration-process
                    :command (mcp-server-config-command config)
                    :arguments (mcp-server-config-arguments config)
                    :working-directory (mcp-server-config-working-directory config)
                    :environment (mcp-server-config-environment config)))
           (integration-error (condition)
             (error 'mcp-transport-error
                    :server-id (%mcp-server-id client)
                    :reason (integration-error-reason condition))))))
      (:http
       (unless (%mcp-client-http-transport client)
         (setf (%mcp-client-http-transport client)
               (make-curl-http-transport)))))
    client))

(defun %mcp-empty-object ()
  (make-json-object nil))

(defun %mcp-coerce-object (value context)
  (cond
    ((null value) (%mcp-empty-object))
    ((json-object-p value) value)
    ((and (%plist-p value)
          (loop for (key nil) on value by #'cddr always (symbolp key)))
     (%data-to-json value))
    (t (%data-error "~A must be a JSON object or property list, got ~S." context value))))

(defun %mcp-current-deadline (client timeout)
  (let ((effective (or timeout (mcp-server-config-timeout (%mcp-client-config client)))))
    (%deadline-from-timeout effective)))

(defun %mcp-json-id-equal-p (left right)
  (cond
    ((and (numberp left) (numberp right)) (= left right))
    ((and (stringp left) (stringp right)) (string= left right))
    (t (equal left right))))

(defun %mcp-validate-jsonrpc-envelope (object context)
  (%json-object object context)
  (let ((version (json-object-get object "jsonrpc" nil)))
    (unless (string= version "2.0")
      (%data-error "~A must have jsonrpc \"2.0\"." context)))
  object)

(defun %mcp-process-transport-error-p (condition)
  (typep condition 'mcp-transport-error))

(defun %mcp-stdio-read-object (client &key deadline cancellation-token)
  (let ((line (%process-read-line
               (%mcp-client-process client)
               :deadline deadline
               :cancellation-token cancellation-token
               :timeout-condition 'mcp-timeout
               :cancel-condition 'mcp-cancelled)))
    (when (null line)
      (let ((stderr (integration-process-stderr (%mcp-client-process client))))
        (error 'mcp-transport-error
               :server-id (%mcp-server-id client)
               :reason (if (plusp (length stderr))
                           (format nil "MCP server closed its output unexpectedly: ~A" stderr)
                           "MCP server closed its output unexpectedly."))))
    (let ((decoded (%decode-json line)))
      (%mcp-validate-jsonrpc-envelope decoded "MCP message"))))

(defun %mcp-stdio-write-object (client object &key deadline cancellation-token)
  (let ((text (%encode-json object)))
    (%ensure-payload-size text +integration-max-result-bytes+ "MCP request")
    (%process-write-line (%mcp-client-process client)
                         text
                         :deadline deadline
                         :cancellation-token cancellation-token
                         :timeout-condition 'mcp-timeout
                         :cancel-condition 'mcp-cancelled)))

(defun %mcp-response-error (client object expected-id)
  (when (json-object-has-key-p object "error")
    (let* ((error-object (%json-object (json-object-get object "error")
                                       "MCP JSON-RPC error"))
           (code (let ((code (json-object-get error-object "code" nil)))
                   (if (integerp code) code -32603)))
           (message (let ((message (json-object-get error-object "message" "")))
                      (if (stringp message) message "MCP JSON-RPC error.")))
           (data (let ((data (json-object-get error-object "data" :null)))
                   (unless (eq data :null) (%json-to-data data)))))
      (error 'mcp-json-rpc-error
             :server-id (%mcp-server-id client)
             :code code
             :message message
             :data data
             :reason (format nil "JSON-RPC error ~D for request ~S: ~A"
                             code expected-id message))))
  (unless (json-object-has-key-p object "result")
    (%data-error "MCP response is missing both result and error."))
  (json-object-get object "result"))

(defvar *mcp-active-execution-context* nil
  "Dynamically bound tool execution context for server-initiated MCP requests.")

(defun %mcp-record-notification-unlocked (client message)
  (let* ((method (json-object-get message "method" nil))
         (params (json-object-get message "params" :null)))
    (when (and (stringp method) (plusp (length method)))
      (let ((entry (list :method method
                         :params (if (%json-null-p params)
                                     nil
                                     (%json-to-data params)))))
        (setf (%mcp-client-notification-queue client)
              (cons entry (%mcp-client-notification-queue client)))
        (when (> (length (%mcp-client-notification-queue client)) 100)
          (setf (%mcp-client-notification-queue client)
                (subseq (%mcp-client-notification-queue client) 0 100)))))
    t))

(defun %mcp-take-notifications-unlocked (client)
  (let ((queue (reverse (%mcp-client-notification-queue client))))
    (setf (%mcp-client-notification-queue client) '())
    queue))

(defun %mcp-elicitation-schema-summary (schema)
  (let* ((properties (json-object-get schema "properties" nil))
         (required (json-object-get schema "required" nil))
         (required-names (if (json-array-p required)
                             (json-array-items required)
                             '())))
    (format nil "~{~A~^, ~}"
            (loop for (name . subschema) in (if (json-object-p properties)
                                                (json-object-entries properties)
                                                '())
                  for type = (and (json-object-p subschema)
                                  (json-object-get subschema "type" "any"))
                  collect (format nil "~A (~A~:[~; required~])"
                                  name type (member name required-names :test #'string=))))))

(defun %mcp-validate-elicitation-schema (value)
  (unless (json-object-p value)
    (%data-error "MCP elicitation requestedSchema must be a JSON object."))
  (let ((properties (json-object-get value "properties" nil)))
    (unless (json-object-p properties)
      (%data-error "MCP elicitation requestedSchema must include a properties object."))
    (when (> (length (json-object-entries properties)) 32)
      (%data-error "MCP elicitation requestedSchema supports at most 32 properties."))
    (dolist (entry (json-object-entries properties))
      (let ((name (car entry))
            (schema (cdr entry)))
        (unless (and (stringp name) (plusp (length name)))
          (%data-error "MCP elicitation property names must be non-empty strings."))
        (unless (json-object-p schema)
          (%data-error "MCP elicitation property ~S schema must be a JSON object." name))
        (let ((type (json-object-get schema "type" nil)))
          (unless (member type '("string" "number" "integer" "boolean") :test #'string=)
            (%data-error "MCP elicitation property ~S has unsupported type ~S."
                         name type)))
        (when (json-object-has-key-p schema "properties")
          (%data-error "MCP elicitation nested objects are not supported for ~S." name))
        (when (json-object-has-key-p schema "items")
          (%data-error "MCP elicitation arrays are not supported for ~S." name))))
    (let ((required (json-object-get value "required" nil)))
      (when required
        (%json-array required "MCP elicitation requestedSchema required")
        (dolist (name (json-array-items required))
          (unless (and (stringp name)
                       (json-object-has-key-p properties name))
            (%data-error "MCP elicitation required property ~S is not declared." name)))))
    value))

(defun %mcp-json-to-lisp-object (value context)
  (cond
    ((json-object-p value) value)
    ((null value) (make-json-object nil))
    ((and (listp value) (evenp (length value))
          (loop for (key nil) on value by #'cddr always (symbolp key)))
     (let ((object (%mcp-coerce-object value context)))
       object))
    (t (%data-error "~A must be a JSON object or property list." context))))

(defun %mcp-elicitation-response-object (client request response)
  (let* ((response (%mcp-json-to-lisp-object response "MCP elicitation response object"))
         (action (json-object-get response "action" nil)))
    (unless (member action '("accept" "decline" "cancel") :test #'string=)
      (error 'mcp-elicitation-error
             :server-id (%mcp-server-id client)
             :reason (format nil "MCP elicitation response action must be accept, decline, or cancel, got ~S."
                             action)))
    (if (string= action "accept")
        (let* ((schema (getf request :requested-schema))
               (content (json-object-get response "content" nil)))
          (unless (json-object-p content)
            (error 'mcp-elicitation-error
                   :server-id (%mcp-server-id client)
                   :reason "MCP elicitation accept response requires a JSON object content field."))
          (handler-case
              (%validate-json-schema-value schema content)
            (data-validation-error (condition)
              (error 'mcp-elicitation-error
                     :server-id (%mcp-server-id client)
                     :reason (format nil "MCP elicitation content does not match requestedSchema: ~A"
                                     (integration-error-reason condition)))))
          (make-json-object (list (cons "action" "accept")
                                  (cons "content" content))))
        (make-json-object (list (cons "action" action))))))

(defun %mcp-default-elicitation-handler (client request)
  (let* ((execution-context *mcp-active-execution-context*)
         (hook (and execution-context
                    (tool-execution-context-question-hook execution-context))))
    (if (null hook)
        (make-json-object (list (cons "action" "decline")))
        (let* ((message (getf request :message))
               (schema (getf request :requested-schema))
               (prompt (format nil "MCP server ~A requests input: ~A~%~%Reply with a JSON object matching fields: ~A, or reply 'cancel' to decline."
                               (%mcp-server-id client)
                               message
                               (%mcp-elicitation-schema-summary schema)))
               (question
                 (make-question-request
                  :definition (tool-execution-context-definition execution-context)
                  :permission (tool-execution-context-permission execution-context)
                  :arguments nil
                  :prompt prompt
                  :options nil
                  :context (list :mcp-elicitation t
                                 :server-id (%mcp-server-id client))
                  :execution-context execution-context))
               (answer (request-user-question hook question)))
          (cond
            ((not (stringp answer))
             (make-json-object (list (cons "action" "decline"))))
            (t
             (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) answer)))
               (cond
                 ((zerop (length trimmed))
                  (make-json-object (list (cons "action" "decline"))))
                 ((string-equal trimmed "cancel")
                  (make-json-object (list (cons "action" "cancel"))))
                 ((member trimmed '("decline" "declined") :test #'string-equal)
                  (make-json-object (list (cons "action" "decline"))))
                 (t
                  (handler-case
                      (let* ((decoded (%decode-json trimmed))
                             (content (%json-object decoded "MCP elicitation user JSON")))
                        (%validate-json-schema-value schema content)
                        (make-json-object (list (cons "action" "accept")
                                                (cons "content" content))))
                    (error ()
                      (make-json-object (list (cons "action" "decline"))))))))))))))

(defun %mcp-handle-elicitation-request (client message)
  (let* ((params (%json-object (json-object-get message "params" nil)
                              "MCP elicitation params"))
         (text (%json-string (%json-object-required params "message" "MCP elicitation params")
                             "MCP elicitation message" :allow-empty nil))
         (schema-json (%json-object (%json-object-required params "requestedSchema"
                                                          "MCP elicitation params")
                                    "MCP elicitation requestedSchema")))
    (when (> (%utf8-length text) 8192)
      (%data-error "MCP elicitation message exceeds 8192 bytes."))
    (%mcp-validate-elicitation-schema schema-json)
    (let* ((request (list :server-id (%mcp-server-id client)
                          :message text
                          :requested-schema schema-json))
           (handler (or (%mcp-client-elicitation-handler client)
                        (lambda (req)
                          (%mcp-default-elicitation-handler client req))))
           (response (handler-case (funcall handler request)
                       (mcp-elicitation-error (condition) (error condition))
                       (error (condition)
                         (error 'mcp-elicitation-error
                                :server-id (%mcp-server-id client)
                                :reason (format nil "MCP elicitation handler failed: ~A"
                                                condition))))))
      (%mcp-elicitation-response-object client request response))))

(defun %mcp-sampling-block-text (block context)
  (%json-object block context)
  (let ((type (%json-string (%json-object-required block "type" context)
                            (format nil "~A type" context))))
    (cond
      ((string= type "text")
       (%json-string (%json-object-required block "text" context)
                     (format nil "~A text" context) :allow-empty t))
      (t
       (%data-error "~A content type ~S is not supported for MCP sampling."
                    context type)))))

(defun %mcp-sampling-content-text (content context)
  (cond
    ((stringp content) content)
    ((json-object-p content) (%mcp-sampling-block-text content context))
    ((json-array-p content)
     (format nil "~{~A~^~%~}"
             (loop for item in (json-array-items content)
                   collect (%mcp-sampling-block-text item context))))
    (t (%data-error "~A must be a string, content block object, or array." context))))

(defun %mcp-parse-sampling-request (client message)
  (let* ((params (%json-object (json-object-get message "params" nil)
                              "MCP sampling params"))
         (messages-json (%mcp-json-object-array params "messages" "MCP sampling params"))
         (items (json-array-items messages-json))
         (config (%mcp-client-config client))
         (max-tokens-config (mcp-server-config-sampling-max-tokens config))
         (max-tokens (let ((value (json-object-get params "maxTokens" max-tokens-config)))
                       (unless (and (integerp value) (plusp value))
                         (%data-error "MCP sampling maxTokens must be a positive integer."))
                       (min value max-tokens-config)))
         (system-prompt (json-object-get params "systemPrompt" nil))
         (temperature (json-object-get params "temperature" nil))
         (stop-sequences (json-object-get params "stopSequences" nil))
         (model-preferences (json-object-get params "modelPreferences" nil)))
    (when (> (length items) 64)
      (%data-error "MCP sampling supports at most 64 messages."))
    (when (and system-prompt (not (stringp system-prompt)))
      (%data-error "MCP sampling systemPrompt must be a string."))
    (when (and system-prompt (> (%utf8-length system-prompt) 65536))
      (%data-error "MCP sampling systemPrompt exceeds 65536 bytes."))
    (when (and temperature
               (not (and (realp temperature) (<= 0 temperature 2))))
      (%data-error "MCP sampling temperature must be a real in [0,2]."))
    (when (and model-preferences (not (json-object-p model-preferences)))
      (%data-error "MCP sampling modelPreferences must be a JSON object."))
    (when stop-sequences
      (%json-array stop-sequences "MCP sampling stopSequences")
      (unless (and (<= (length (json-array-items stop-sequences)) 16)
                   (every #'stringp (json-array-items stop-sequences)))
        (%data-error "MCP sampling stopSequences must be an array of at most 16 strings.")))
    (let ((messages '())
          (total 0))
      (dolist (item items)
        (let* ((object (%json-object item "MCP sampling message"))
               (role (%json-string (%json-object-required object "role" "MCP sampling message")
                                   "MCP sampling message role"))
               (content (%mcp-sampling-content-text
                         (%json-object-required object "content" "MCP sampling message")
                         "MCP sampling message content")))
          (unless (member role '("user" "assistant") :test #'string=)
            (%data-error "MCP sampling message role must be user or assistant."))
          (incf total (%utf8-length content))
          (when (> total +integration-max-result-bytes+)
            (error 'mcp-payload-too-large
                   :reason "MCP sampling input exceeds the integration payload limit."))
          (push (list :role role :text content) messages)))
      (list :server-id (%mcp-server-id client)
            :messages (nreverse messages)
            :system-prompt system-prompt
            :max-tokens max-tokens
            :temperature temperature
            :stop-sequences (and stop-sequences (copy-list (json-array-items stop-sequences)))
            :model-preferences (and model-preferences (%json-to-data model-preferences))))))

(defun %mcp-handler-result-get (result key &optional default)
  (cond
    ((json-object-p result)
     (json-object-get result key default))
    ((and (listp result) (evenp (length result))
          (loop for (k nil) on result by #'cddr always (symbolp k)))
     (let ((keyword (intern (string-upcase key) :keyword)))
       (if (loop for (k nil) on result by #'cddr thereis (eq k keyword))
           (getf result keyword)
           default)))
    (t default)))

(defun %mcp-sampling-response-object (client result)
  (let ((text nil)
        (model "mcp-sampling")
        (stop-reason "endTurn")
        (role "assistant"))
    (cond
      ((stringp result)
       (setf text result))
      ((or (json-object-p result)
           (and (listp result) (evenp (length result))))
       (let ((content (%mcp-handler-result-get result "content" nil))
             (raw-model (%mcp-handler-result-get result "model" "mcp-sampling"))
             (raw-stop (%mcp-handler-result-get result "stopReason" "endTurn"))
             (raw-role (%mcp-handler-result-get result "role" "assistant")))
         (setf text
               (cond
                 ((stringp content) content)
                 ((json-object-p content)
                  (let ((value (json-object-get content "text" nil)))
                    (if (stringp value) value "")))
                 ((and (listp content) (evenp (length content)))
                  (let ((value (%mcp-handler-result-get content "text" "")))
                    (if (stringp value) value "")))
                 (t "")))
         (when (and (stringp raw-model) (plusp (length raw-model)))
           (setf model raw-model))
         (when (and (stringp raw-stop) (plusp (length raw-stop)))
           (setf stop-reason raw-stop))
         (when (and (stringp raw-role) (string-equal raw-role "assistant"))
           (setf role "assistant"))
         (unless (and (stringp content) (plusp (length content)))
           (error 'mcp-sampling-error
                  :server-id (%mcp-server-id client)
                  :reason "MCP sampling handler returned invalid content."))))
      (t
       (error 'mcp-sampling-error
              :server-id (%mcp-server-id client)
              :reason "MCP sampling handler must return a string, plist, or JSON object.")))
    (when (> (%utf8-length text) +integration-max-result-bytes+)
      (error 'mcp-payload-too-large
             :reason "MCP sampling output exceeds the integration payload limit."))
    (make-json-object
     (list (cons "role" role)
           (cons "content" (make-json-object (list (cons "type" "text")
                                                   (cons "text" text))))
           (cons "model" model)
           (cons "stopReason" stop-reason)))))

(defun %mcp-handle-sampling-request (client message)
  (let* ((config (%mcp-client-config client))
         (handler (%mcp-client-sampling-handler client)))
    (unless (and (eq (mcp-server-config-sampling-policy config) :allow) handler)
      (error 'mcp-capability-error
             :server-id (%mcp-server-id client)
             :reason "MCP sampling is not enabled for this client."))
    (let* ((request (%mcp-parse-sampling-request client message))
           (result (handler-case (funcall handler request)
                     (mcp-sampling-error (condition) (error condition))
                     (error (condition)
                       (error 'mcp-sampling-error
                              :server-id (%mcp-server-id client)
                              :reason (format nil "MCP sampling handler failed: ~A"
                                              condition))))))
      (%mcp-sampling-response-object client result))))

(defun %mcp-write-server-response (client id result deadline cancellation-token)
  (%mcp-stdio-write-object
   client
   (make-json-object (list (cons "jsonrpc" "2.0")
                           (cons "id" id)
                           (cons "result" result)))
   :deadline deadline
   :cancellation-token cancellation-token))

(defun %mcp-write-server-error (client id code message deadline cancellation-token)
  (%mcp-stdio-write-object
   client
   (make-json-object
    (list (cons "jsonrpc" "2.0")
          (cons "id" id)
          (cons "error"
                (make-json-object (list (cons "code" code)
                                        (cons "message" message))))))
   :deadline deadline
   :cancellation-token cancellation-token))

(defun %mcp-roots-result (client)
  (make-json-object
   (list (cons "roots"
               (make-json-array
                (mapcar (lambda (root)
                          (make-json-object
                           (list (cons "uri" (getf root :uri))
                                 (cons "name" (getf root :name)))))
                        (mcp-client-roots client)))))))

(defun %mcp-handle-server-request-unlocked (client message deadline cancellation-token)
  (let ((id (json-object-get message "id" nil))
        (method (json-object-get message "method" nil)))
    (cond
      ((and (stringp method) (string= method "ping"))
       (%mcp-write-server-response client id (%mcp-empty-object) deadline cancellation-token))
      ((and (stringp method) (string= method "roots/list"))
       (%mcp-write-server-response client id (%mcp-roots-result client)
                                     deadline cancellation-token))
      ((and (stringp method) (string= method "elicitation/create"))
       (let ((config (%mcp-client-config client)))
         (if (not (eq (mcp-server-config-elicitation-policy config) :ask))
             (%mcp-write-server-error client id -32601
                                      "MCP elicitation is not enabled for this client."
                                      deadline cancellation-token)
             (handler-case
                 (%mcp-write-server-response
                  client id (%mcp-handle-elicitation-request client message)
                  deadline cancellation-token)
               (data-validation-error (condition)
                 (%mcp-write-server-error client id -32602
                                          (integration-error-reason condition)
                                          deadline cancellation-token))
               (mcp-elicitation-error (condition)
                 (%mcp-write-server-error client id -32603
                                          (format nil "MCP elicitation error: ~A"
                                                  (integration-error-reason condition))
                                          deadline cancellation-token))
               (error (condition)
                 (%mcp-write-server-error client id -32603
                                          (format nil "MCP elicitation failed: ~A"
                                                  (princ-to-string condition))
                                          deadline cancellation-token))))))
      ((and (stringp method) (string= method "sampling/createMessage"))
       (handler-case
           (%mcp-write-server-response
            client id (%mcp-handle-sampling-request client message)
            deadline cancellation-token)
         (mcp-sampling-error (condition)
           (%mcp-write-server-error client id -32603
                                    (integration-error-reason condition)
                                    deadline cancellation-token))
         (mcp-capability-error (condition)
           (%mcp-write-server-error client id -32601
                                    (integration-error-reason condition)
                                    deadline cancellation-token))
         (mcp-payload-too-large (condition)
           (%mcp-write-server-error client id -32603
                                    (integration-error-reason condition)
                                    deadline cancellation-token))
         (data-validation-error (condition)
           (%mcp-write-server-error client id -32602
                                    (integration-error-reason condition)
                                    deadline cancellation-token))
         (error (condition)
           (%mcp-write-server-error client id -32603
                                    (format nil "MCP sampling failed: ~A"
                                            (princ-to-string condition))
                                    deadline cancellation-token))))
      (t
       (%mcp-write-server-error client id -32601
                                (format nil "Unsupported MCP server request method ~A."
                                        method)
                                deadline cancellation-token)))
    t))


(defun %mcp-stdio-request (client method params request-id
                                  &key deadline cancellation-token)
  (let ((request (make-json-object
                  (list (cons "jsonrpc" "2.0")
                        (cons "id" request-id)
                        (cons "method" method)
                        (cons "params" params)))))
    (handler-case
        (progn
          (%mcp-stdio-write-object client request
                                   :deadline deadline
                                   :cancellation-token cancellation-token)
          (loop
            (let ((message (%mcp-stdio-read-object
                            client :deadline deadline
                                   :cancellation-token cancellation-token)))
              (let ((method (json-object-get message "method" nil))
                    (message-id (json-object-get message "id" :null)))
                (cond
                  ((and (stringp method) (not (%json-null-p message-id)))
                   (%mcp-handle-server-request-unlocked client message deadline cancellation-token))
                  (method
                   (%mcp-record-notification-unlocked client message))
                  ((and (not (%json-null-p message-id))
                        (%mcp-json-id-equal-p message-id request-id))
                   (return (%mcp-response-error client message request-id)))
                  (t
                   ;; Response for an older/cancelled request: skip.
                   nil))))))
      (mcp-cancelled (condition)
        (ailh-kernel:with-cleanup-errors-ignored
       (%mcp-stdio-write-object
           client
           (make-json-object
            (list (cons "jsonrpc" "2.0")
                  (cons "method" "notifications/cancelled")
                  (cons "params"
                        (make-json-object
                         (list (cons "requestId" request-id)
                               (cons "reason" "cancelled by client")))))))
           :deadline (%deadline-from-timeout 0.2))
        (error condition))
      (mcp-timeout (condition)
        (ailh-kernel:with-cleanup-errors-ignored
       (%mcp-stdio-write-object
           client
           (make-json-object
            (list (cons "jsonrpc" "2.0")
                  (cons "method" "notifications/cancelled")
                  (cons "params"
                        (make-json-object
                         (list (cons "requestId" request-id)
                               (cons "reason" "request timed out")))))))
           :deadline (%deadline-from-timeout 0.2))
        (error condition)))))

(defun %mcp-http-headers (client)
  (let* ((config (%mcp-client-config client))
         (provider (%mcp-client-authorization-provider client))
         (auth-headers (and provider (mcp-authorization-headers provider))))
    (append (mcp-server-config-headers config)
            auth-headers
            (list (cons "Content-Type" "application/json")
                  (cons "Accept" "application/json, text/event-stream")
                  (cons "MCP-Protocol-Version"
                        (or (mcp-client-protocol-version client)
                            +mcp-protocol-version+))))))

(defun %mcp-sse-data-events (body)
  (let ((events '())
        (data-lines '())
        (lines (uiop:split-string body :separator '(#\Newline))))
    (flet ((flush-event ()
             (when data-lines
               (let ((data (format nil "~{~A~^~%~}" (nreverse data-lines))))
                 (push data events)
                 (setf data-lines '())))))
      (dolist (raw-line lines)
        (let ((line (string-right-trim '(#\Return) raw-line)))
          (cond
            ((string= line "")
             (flush-event))
            ((uiop:string-prefix-p "data:" line)
             (let ((value (subseq line 5)))
               (when (and (plusp (length value))
                          (char= (char value 0) #\Space))
                 (setf value (subseq value 1)))
               (push value data-lines)))
            (t nil))))
      (flush-event))
    (nreverse events)))

(defun %mcp-inspect-http-message (client message)
  "Record notifications and reject unsupported server-initiated HTTP requests.
Return true when MESSAGE is a response (no method)."
  (let ((method (json-object-get message "method" nil))
        (message-id (json-object-get message "id" :null)))
    (cond
      ((and (stringp method) (not (%json-null-p message-id)))
       (error 'mcp-protocol-error
              :server-id (%mcp-server-id client)
              :reason "MCP server-initiated requests over HTTP are not supported; use stdio for elicitation/sampling/roots callbacks."))
      (method
       (%mcp-record-notification-unlocked client message)
       nil)
      (t t))))

(defun %mcp-parse-http-body (client body content-type request-id)
  (cond
    ((and content-type
          (search "text/event-stream" (string-downcase content-type)))
     (let ((responses '()))
       (dolist (data (%mcp-sse-data-events body))
         (unless (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) data)))
           (let ((decoded (%decode-json data)))
             (%mcp-validate-jsonrpc-envelope decoded "MCP SSE message")
             (when (%mcp-inspect-http-message client decoded)
               (push decoded responses)))))
       (or (find-if (lambda (message)
                      (and (json-object-has-key-p message "id")
                           (%mcp-json-id-equal-p (json-object-get message "id")
                                                 request-id)))
                    responses)
           (error 'mcp-protocol-error
                  :server-id (%mcp-server-id client)
                  :reason "MCP SSE response did not contain the request response."))))
    (t
     (let ((decoded (%decode-json body)))
       (%mcp-validate-jsonrpc-envelope decoded "MCP HTTP response")
       (%mcp-inspect-http-message client decoded)
       (unless (and (json-object-has-key-p decoded "id")
                    (%mcp-json-id-equal-p (json-object-get decoded "id")
                                          request-id))
         (%data-error "MCP HTTP response id does not match request ~S." request-id))
       decoded))))

(defun %mcp-http-send-once (client body timeout cancellation-token deadline)
  (let* ((config (%mcp-client-config client))
         (request (make-http-request
                   :method :post
                   :url (mcp-server-config-url config)
                   :headers (%mcp-http-headers client)
                   :body body
                   :timeout timeout
                   :idle-timeout timeout
                   :cancellation-token cancellation-token)))
    (handler-case
        (http-transport-send (%mcp-client-http-transport client) request)
      (http-transport-error (condition)
        (cond
          ((%cancellation-requested-p cancellation-token)
           (error 'mcp-cancelled :reason "MCP HTTP request was cancelled."))
          ((%deadline-expired-p deadline)
           (error 'mcp-timeout :reason "MCP HTTP request timed out."))
          (t
           (error 'mcp-transport-error
                  :server-id (%mcp-server-id client)
                  :reason (princ-to-string condition)))))
      (error (condition)
        (if (or (typep condition 'mcp-error)
                (typep condition 'data-validation-error)
                (typep condition 'integration-error))
            (error condition)
            (error 'mcp-transport-error
                   :server-id (%mcp-server-id client)
                   :reason (princ-to-string condition)))))))

(defun %mcp-http-post (client payload &key cancellation-token deadline request-id timeout)
  (let* ((config (%mcp-client-config client))
         (body (%encode-json payload))
         (effective-timeout (or timeout
                                (mcp-server-config-timeout config)
                                +integration-default-timeout+))
         (provider (%mcp-client-authorization-provider client))
         (response nil))
    (%ensure-payload-size body +integration-max-result-bytes+ "MCP HTTP request")
    (setf response (%mcp-http-send-once client body effective-timeout
                                        cancellation-token deadline))
    (when (and (= (http-response-status response) 401) provider)
      (mcp-authorization-invalidate provider)
      (setf response (%mcp-http-send-once client body effective-timeout
                                          cancellation-token deadline)))
    (when (%cancellation-requested-p cancellation-token)
      (error 'mcp-cancelled :reason "MCP HTTP request was cancelled."))
    (when (%deadline-expired-p deadline)
      (error 'mcp-timeout :reason "MCP HTTP request timed out."))
    (let ((status (http-response-status response)))
      (unless (<= 200 status 299)
        (let ((response-body (or (http-response-body response) "")))
          (error 'mcp-transport-error
                 :server-id (%mcp-server-id client)
                 :reason (format nil "MCP HTTP server returned status ~D: ~A"
                                 status
                                 (subseq response-body 0
                                         (min 512 (length response-body)))))))
      (if (null request-id)
          :accepted
          (let* ((raw-body (or (http-response-body response) ""))
                 (content-type (http-response-header response "Content-Type")))
            (when (or (zerop (length raw-body))
                      (> (%utf8-length raw-body) +integration-max-result-bytes+))
              (error 'mcp-protocol-error
                     :server-id (%mcp-server-id client)
                     :reason "MCP HTTP response body is empty or exceeds the integration limit."))
            (%mcp-parse-http-body client raw-body content-type request-id))))))

(defun %mcp-http-request (client method params request-id
                                 &key deadline cancellation-token timeout)
  (let ((payload (make-json-object
                  (list (cons "jsonrpc" "2.0")
                        (cons "id" request-id)
                        (cons "method" method)
                        (cons "params" params)))))
    (let ((object (%mcp-http-post client payload
                                  :cancellation-token cancellation-token
                                  :deadline deadline
                                  :request-id request-id
                                  :timeout timeout)))
      (%mcp-response-error client object request-id))))

(defun %mcp-http-notify (client method params &key cancellation-token deadline timeout)
  (let ((payload (make-json-object
                  (list (cons "jsonrpc" "2.0")
                        (cons "method" method)
                        (cons "params" params)))))
    (%mcp-http-post client payload
                    :cancellation-token cancellation-token
                    :deadline deadline
                    :request-id nil
                    :timeout timeout)))

(defun %mcp-send-notification (client method &optional params
                                      cancellation-token deadline)
  (let ((params (or params (%mcp-empty-object))))
    (%with-mcp-errors (client)
      (ecase (mcp-server-config-transport (%mcp-client-config client))
        (:stdio
         (let ((message (make-json-object
                         (list (cons "jsonrpc" "2.0")
                               (cons "method" method)
                               (cons "params" params)))))
           (%mcp-stdio-write-object client message
                                    :deadline deadline
                                    :cancellation-token cancellation-token)))
        (:http
         (%mcp-http-notify client method params
                           :cancellation-token cancellation-token
                           :deadline deadline))))))

(defun %mcp-request-unlocked (client method params
                                     &key cancellation-token timeout)
  (mcp-client-connect client)
  (let* ((deadline (%mcp-current-deadline client timeout))
         (params (%mcp-coerce-object params (format nil "MCP ~A params" method)))
         (request-id (incf (%mcp-client-next-id client))))
    (%with-mcp-errors (client)
      (ecase (mcp-server-config-transport (%mcp-client-config client))
        (:stdio
         (%mcp-stdio-request client method params request-id
                             :deadline deadline
                             :cancellation-token cancellation-token))
        (:http
         (%mcp-http-request client method params request-id
                            :deadline deadline
                            :cancellation-token cancellation-token
                            :timeout timeout))))))

(defun mcp-client-request (client method params &key cancellation-token timeout)
  "Send one JSON-RPC request and return its decoded result value."
  (check-type client mcp-client)
  (call-with-telemetry-span
   "mcp.request" :client
   (lambda ()
     (unless (and (stringp method) (plusp (length method)))
       (error 'mcp-protocol-error
              :server-id (%mcp-server-id client)
              :reason "MCP method must be a non-empty string."))
     (%with-mcp-client-lock (client)
       (%mcp-request-unlocked client method params
                              :cancellation-token cancellation-token
                              :timeout timeout)))
   :attributes (list :mcp.server.id (%mcp-server-id client)
                     :mcp.method method)))

(defun %mcp-json-object-array (object key context)
  (let ((value (%json-object-required object key context)))
    (%json-array value (format nil "~A ~A" context key))))

(defun mcp-client-roots (client)
  "Return a copy of CLIENT's configured MCP roots plist entries."
  (check-type client mcp-client)
  (copy-tree (%mcp-client-roots-slot client)))

(defun mcp-client-set-roots (client roots &key cancellation-token timeout)
  "Replace CLIENT's MCP roots, notify the server when initialized, and return the new roots."
  (check-type client mcp-client)
  (let ((normalized (%normalize-mcp-roots roots)))
    (%with-mcp-client-lock (client)
      (setf (%mcp-client-roots-slot client) normalized)
      (when (%mcp-client-initialized-p-slot client)
        (%mcp-send-notification client "notifications/roots/list_changed"
                                (%mcp-empty-object)
                                cancellation-token
                                (%deadline-from-timeout
                                 (or timeout
                                     (mcp-server-config-timeout
                                      (%mcp-client-config client)))))))
    normalized))

