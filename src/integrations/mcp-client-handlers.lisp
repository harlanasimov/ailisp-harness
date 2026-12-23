(in-package #:ailh-integrations)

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
