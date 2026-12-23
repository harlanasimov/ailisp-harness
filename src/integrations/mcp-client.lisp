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

(defun %mcp-json-object-array (object key context)
  (let ((value (%json-object-required object key context)))
    (%json-array value (format nil "~A ~A" context key))))

(defun mcp-client-roots (client)
  "Return a copy of CLIENT's configured MCP roots plist entries."
  (check-type client mcp-client)
  (copy-tree (%mcp-client-roots-slot client)))
