(in-package #:lisp-harness.integrations)

;;; MCP server configuration and client

(defun %normalize-integration-id (value context)
  (let ((id (cond
              ((stringp value) (copy-seq value))
              ((symbolp value) (string-downcase (symbol-name value)))
              (t nil))))
    (unless (and id
                 (plusp (length id))
                 (<= (length id) 64)
                 (every (lambda (char)
                          (or (alphanumericp char)
                              (member char '(#\- #\_) :test #'char=)))
                        id))
      (error 'invalid-integration-config
             :reason (format nil "~A id must be a non-empty string of letters, digits, '-' or '_', got ~S."
                             context value)))
    id))

(defun %normalize-transport (value context)
  (let ((transport (cond
                     ((keywordp value) value)
                     ((stringp value) (intern (string-upcase value) :keyword))
                     ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
                     (t nil))))
    (unless (member transport '(:stdio :http) :test #'eq)
      (error 'invalid-integration-config
             :reason (format nil "~A transport must be :STDIO or :HTTP, got ~S."
                             context value)))
    transport))

(defun %normalize-loading-policy (value)
  (let ((policy (cond
                  ((keywordp value) value)
                  ((stringp value) (intern (string-upcase value) :keyword))
                  ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
                  (t nil))))
    (unless (member policy '(:eager :lazy) :test #'eq)
      (error 'invalid-integration-config
             :reason (format nil "MCP tool-loading policy must be :EAGER or :LAZY, got ~S."
                             value)))
    policy))

(defun %normalize-timeout (value context &key allow-nil)
  (let ((timeout (or value +integration-default-timeout+)))
    (unless (or (and allow-nil (null value))
                (and (realp timeout) (plusp timeout)))
      (error 'invalid-integration-config
             :reason (format nil "~A timeout must be ~:[a positive real~;NIL or a positive real~], got ~S."
                             context allow-nil value)))
    timeout))

(defun %validate-http-url (url context)
  (unless (and (stringp url)
               (plusp (length url))
               (not (position #\Null url))
               (not (position #\Newline url))
               (not (position #\Return url))
               (not (position #\Space url))
               (not (position #\Tab url))
               (or (uiop:string-prefix-p "http://" url)
                   (uiop:string-prefix-p "https://" url)))
    (error 'invalid-integration-config
           :reason (format nil "~A URL must be an absolute http:// or https:// string, got ~S."
                           context url)))
  url)

(defclass <mcp-server-config> ()
  ((id :initarg :id :reader mcp-server-config-id)
   (transport :initarg :transport :reader mcp-server-config-transport)
   (command :initarg :command :initform nil :reader mcp-server-config-command)
   (arguments :initarg :arguments :initform '() :reader mcp-server-config-arguments)
   (environment :initarg :environment :initform '() :reader mcp-server-config-environment)
   (working-directory :initarg :working-directory :initform nil
                      :reader mcp-server-config-working-directory)
   (url :initarg :url :initform nil :reader mcp-server-config-url)
   (headers :initarg :headers :initform '() :reader mcp-server-config-headers)
   (timeout :initarg :timeout :reader mcp-server-config-timeout)
   (allow-tools :initarg :allow-tools :initform '() :reader mcp-server-config-allow-tools)
   (deny-tools :initarg :deny-tools :initform '() :reader mcp-server-config-deny-tools)
   (tool-loading-policy :initarg :tool-loading-policy :reader mcp-server-config-tool-loading-policy)
   (auto-approve-read-only-p :initarg :auto-approve-read-only-p
                             :reader mcp-server-config-auto-approve-read-only-p)
   (require-approval-for-writes-p :initarg :require-approval-for-writes-p
                                  :reader mcp-server-config-require-approval-for-writes-p))
  (:documentation "Declarative MCP server configuration for stdio or Streamable HTTP."))

(defun make-mcp-server-config (&key id (transport :stdio) command arguments environment
                                     working-directory url headers
                                     (timeout +integration-default-timeout+)
                                     allow-tools deny-tools
                                     (tool-loading-policy :eager)
                                     (auto-approve-read-only-p t)
                                     (require-approval-for-writes-p t))
  "Create and validate an <MCP-SERVER-CONFIG>."
  (let* ((normalized-id (%normalize-integration-id id "MCP server"))
         (normalized-transport (%normalize-transport transport "MCP server"))
         (normalized-timeout (%normalize-timeout timeout "MCP request"))
         (allow (%validate-string-list allow-tools "MCP allow-tools" :allow-empty t))
         (deny (%validate-string-list deny-tools "MCP deny-tools" :allow-empty t))
         (policy (%normalize-loading-policy tool-loading-policy)))
    (unless (member auto-approve-read-only-p '(t nil))
      (error 'invalid-integration-config
             :reason "MCP auto-approve-read-only-p must be T or NIL."))
    (unless (member require-approval-for-writes-p '(t nil))
      (error 'invalid-integration-config
             :reason "MCP require-approval-for-writes-p must be T or NIL."))
    (cond
      ((eq normalized-transport :stdio)
       (unless (and (stringp command) (plusp (length command)))
         (error 'invalid-integration-config
                :reason "MCP stdio configuration requires :COMMAND."))
       (when url
         (error 'invalid-integration-config
                :reason "MCP stdio configuration cannot specify :URL."))
       (when headers
         (error 'invalid-integration-config
                :reason "MCP stdio configuration cannot specify :HEADERS."))
       (let ((command-path (%canonical-existing-file command "MCP stdio command"))
             (args (%validate-string-list arguments "MCP stdio arguments" :allow-empty t))
             (directory (%canonical-directory (or working-directory (uiop:getcwd))
                                              "MCP stdio working directory"))
             (env (%normalize-environment environment)))
         (make-instance '<mcp-server-config>
                        :id normalized-id
                        :transport normalized-transport
                        :command (namestring command-path)
                        :arguments args
                        :environment env
                        :working-directory directory
                        :timeout normalized-timeout
                        :allow-tools allow
                        :deny-tools deny
                        :tool-loading-policy policy
                        :auto-approve-read-only-p auto-approve-read-only-p
                        :require-approval-for-writes-p require-approval-for-writes-p)))
      (t
       (when command
         (error 'invalid-integration-config
                :reason "MCP HTTP configuration cannot specify :COMMAND."))
       (when arguments
         (error 'invalid-integration-config
                :reason "MCP HTTP configuration cannot specify :ARGUMENTS."))
       (make-instance '<mcp-server-config>
                      :id normalized-id
                      :transport normalized-transport
                      :url (%validate-http-url url "MCP HTTP")
                      :headers (%validate-header-alist headers)
                      :timeout normalized-timeout
                      :allow-tools allow
                      :deny-tools deny
                      :tool-loading-policy policy
                      :auto-approve-read-only-p auto-approve-read-only-p
                      :require-approval-for-writes-p require-approval-for-writes-p)))))

(defclass <mcp-remote-tool> ()
  ((name :initarg :name :reader mcp-remote-tool-name)
   (description :initarg :description :initform "" :reader mcp-remote-tool-description)
   (input-schema :initarg :input-schema :reader mcp-remote-tool-input-schema)
   (annotations :initarg :annotations :initform nil :reader mcp-remote-tool-annotations)
   (server-id :initarg :server-id :reader mcp-remote-tool-server-id)
   (read-only-p :initarg :read-only-p :initform nil :reader mcp-remote-tool-read-only-p)
   (destructive-p :initarg :destructive-p :initform nil :reader mcp-remote-tool-destructive-p))
  (:documentation "Discovered MCP tool metadata with validated input schema and annotations."))

(defun %annotations-boolean (annotations key)
  (cond
    ((null annotations) nil)
    ((json-object-p annotations)
     (let ((value (json-object-get annotations key :null)))
       (cond
         ((or (eq value :true) (eq value t)) t)
         ((or (eq value :false) (eq value nil) (eq value :null)) nil)
         (t (%data-error "MCP tool annotation ~S must be boolean." key)))))
    (t (%data-error "MCP tool annotations must be a JSON object."))))

(defun %parse-remote-tool (server-id object)
  (%json-object object "MCP tool descriptor")
  (let* ((name (%json-string (%json-object-required object "name" "MCP tool")
                             "MCP tool name"))
         (description (let ((value (json-object-get object "description" "")))
                        (if (stringp value) value "")))
         (schema (let ((value (json-object-get object "inputSchema" nil)))
                   (cond
                     ((null value) (make-json-object
                                    (list (cons "type" "object")
                                          (cons "properties" (make-json-object nil)))))
                     ((json-object-p value) value)
                     (t (%data-error "MCP tool ~S inputSchema must be a JSON object."
                                     name)))))
         (annotations (let ((value (json-object-get object "annotations" nil)))
                        (cond
                          ((null value) nil)
                          ((json-object-p value) value)
                          (t (%data-error "MCP tool ~S annotations must be a JSON object."
                                          name))))))
    (when (or (> (length name) 128)
              (not (every (lambda (char)
                            (and (>= (char-code char) 33)
                                 (/= (char-code char) 127)))
                          name)))
      (%data-error "MCP tool name ~S contains unsupported characters." name))
    (%schema-properties schema)
    (make-instance '<mcp-remote-tool>
                   :name name
                   :description description
                   :input-schema schema
                   :annotations annotations
                   :server-id server-id
                   :read-only-p (%annotations-boolean annotations "readOnlyHint")
                   :destructive-p (%annotations-boolean annotations "destructiveHint"))))

(defclass <mcp-client> ()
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
   (mutex :initarg :mutex :initform nil :accessor %mcp-client-mutex)
   (tools :initform '() :accessor %mcp-client-tools-cache))
  (:documentation "MCP JSON-RPC client over stdio line framing or Streamable HTTP."))

(defun make-mcp-client (config &key http-transport)
  "Create an <MCP-CLIENT> for CONFIG with optional HTTP transport override."
  (check-type config <mcp-server-config>)
  (when (and http-transport (not (typep http-transport '<http-transport>)))
    (error 'invalid-integration-config
           :reason "MCP :HTTP-TRANSPORT must be NIL or an <HTTP-TRANSPORT>."))
  (make-instance '<mcp-client>
                 :config config
                 :http-transport http-transport
                 :mutex #+sb-thread (sb-thread:make-mutex :name "mcp-client")))

(defun mcp-client-initialized-p (client)
  (check-type client <mcp-client>)
  (%mcp-client-initialized-p-slot client))

(defun %mcp-server-id (client)
  (mcp-server-config-id (%mcp-client-config client)))

(defmacro %with-mcp-client-lock ((client) &body body)
  `(let ((mutex (%mcp-client-mutex ,client)))
     (if (and mutex #+sb-thread t #-sb-thread nil)
         (sb-thread:with-mutex (mutex) ,@body)
         (progn ,@body))))

#-sb-thread
(defmacro %with-mcp-client-lock ((client) &body body)
  (declare (ignore client))
  `(progn ,@body))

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
  (check-type client <mcp-client>)
  (when (%mcp-client-process client)
    (integration-process-close (%mcp-client-process client))
    (setf (%mcp-client-process client) nil))
  (setf (%mcp-client-closed-p client) t
        (%mcp-client-initialized-p-slot client) nil)
  client)

(defun mcp-client-connect (client)
  "Establish the configured transport for CLIENT (stdio process or HTTP)."
  (check-type client <mcp-client>)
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
     (%data->json value))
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
                   (unless (eq data :null) (%json->data data)))))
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
              (cond
                ((and (json-object-has-key-p message "id")
                      (%mcp-json-id-equal-p (json-object-get message "id")
                                            request-id))
                 (return (%mcp-response-error client message request-id)))
                ((json-object-has-key-p message "method")
                 ;; Server notification/request: ignore for now.
                 nil)
                (t
                 ;; Response for an older/cancelled request: skip.
                 nil)))))
      (mcp-cancelled (condition)
        (ignore-errors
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
        (ignore-errors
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
  (let ((config (%mcp-client-config client)))
    (append (mcp-server-config-headers config)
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

(defun %mcp-parse-http-body (client body content-type request-id)
  (cond
    ((and content-type
          (search "text/event-stream" (string-downcase content-type)))
     (let ((messages '()))
       (dolist (data (%mcp-sse-data-events body))
         (unless (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) data)))
           (let ((decoded (%decode-json data)))
             (%mcp-validate-jsonrpc-envelope decoded "MCP SSE message")
             (push decoded messages))))
       (or (find-if (lambda (message)
                      (and (json-object-has-key-p message "id")
                           (%mcp-json-id-equal-p (json-object-get message "id")
                                                 request-id)))
                    messages)
           (error 'mcp-protocol-error
                  :server-id (%mcp-server-id client)
                  :reason "MCP SSE response did not contain the request response."))))
    (t
     (let ((decoded (%decode-json body)))
       (%mcp-validate-jsonrpc-envelope decoded "MCP HTTP response")
       (unless (and (json-object-has-key-p decoded "id")
                    (%mcp-json-id-equal-p (json-object-get decoded "id")
                                          request-id))
         (%data-error "MCP HTTP response id does not match request ~S." request-id))
       decoded))))

(defun %mcp-http-post (client payload &key cancellation-token deadline request-id timeout)
  (let* ((config (%mcp-client-config client))
         (body (%encode-json payload))
         (effective-timeout (or timeout
                                (mcp-server-config-timeout config)
                                +integration-default-timeout+))
         (request (make-http-request
                   :method :post
                   :url (mcp-server-config-url config)
                   :headers (%mcp-http-headers client)
                   :body body
                   :timeout effective-timeout
                   :idle-timeout effective-timeout
                   :cancellation-token cancellation-token)))
    (%ensure-payload-size body +integration-max-result-bytes+ "MCP HTTP request")
    (let ((response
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
              (%mcp-parse-http-body client raw-body content-type request-id)))))))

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
  (check-type client <mcp-client>)
  (unless (and (stringp method) (plusp (length method)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP method must be a non-empty string."))
  (%with-mcp-client-lock (client)
    (%mcp-request-unlocked client method params
                           :cancellation-token cancellation-token
                           :timeout timeout)))

(defun %mcp-ensure-initialized (client)
  (unless (%mcp-client-initialized-p-slot client)
    (mcp-client-initialize client))
  client)

(defun %mcp-initialize-params ()
  (make-json-object
   (list (cons "protocolVersion" +mcp-protocol-version+)
         (cons "capabilities" (make-json-object nil))
         (cons "clientInfo"
               (make-json-object
                (list (cons "name" "lisp-harness")
                      (cons "version" "0.1.0")))))))

(defun %mcp-capabilities->data (capabilities)
  (when capabilities
    (%json-object capabilities "MCP initialize capabilities")
    (loop for (key . value) in (json-object-entries capabilities)
          append (list (intern (string-upcase key) :keyword)
                       (if (and (json-object-p value)
                                (null (json-object-entries value)))
                           t
                           (%json->data value))))))

(defun mcp-client-initialize (client)
  "Initialize CLIENT, negotiate the protocol version, and send initialized."
  (check-type client <mcp-client>)
  (%with-mcp-client-lock (client)
    (when (%mcp-client-initialized-p-slot client)
      (return-from mcp-client-initialize client))
    (let ((result (%mcp-request-unlocked
                   client "initialize" (%mcp-initialize-params))))
      (%with-mcp-errors (client)
        (let* ((object (%json-object result "MCP initialize result"))
               (version (%json-string (%json-object-required object "protocolVersion"
                                                             "MCP initialize result")
                                      "MCP protocolVersion"))
               (server-info (%json-object-optional object "serverInfo" nil))
               (capabilities (%json-object-optional object "capabilities" nil))
               (instructions (json-object-get object "instructions" nil)))
          (unless (member version +mcp-supported-protocol-versions+ :test #'string=)
            (error 'mcp-negotiation-error
                   :server-id (%mcp-server-id client)
                   :reason (format nil "Unsupported MCP protocol version ~S (supported: ~{~A~^, ~})."
                                   version +mcp-supported-protocol-versions+)))
          (when (and server-info (not (json-object-p server-info)))
            (%data-error "MCP initialize serverInfo must be a JSON object."))
          (when (and capabilities (not (json-object-p capabilities)))
            (%data-error "MCP initialize capabilities must be a JSON object."))
          (when (and instructions (not (stringp instructions)))
            (%data-error "MCP initialize instructions must be a string."))
          (setf (mcp-client-protocol-version client) version
                (mcp-client-server-info client) (%json->data server-info)
                (mcp-client-capabilities client) (%mcp-capabilities->data capabilities)
                (mcp-client-instructions client) instructions)
          (%mcp-send-notification client "notifications/initialized" (%mcp-empty-object))
          (setf (%mcp-client-initialized-p-slot client) t)))))
  client)

(defun %mcp-json-object-array (object key context)
  (let ((value (%json-object-required object key context)))
    (%json-array value (format nil "~A ~A" context key))))

(defun %mcp-list-pages (client method result-key parser
                        &key cancellation-token timeout)
  (let ((cursor nil)
        (pages 0)
        (items '())
        (seen 0))
    (loop
      (let* ((params (if cursor
                         (make-json-object (list (cons "cursor" cursor)))
                         (%mcp-empty-object)))
             (result (%json-object (mcp-client-request client method params
                                                       :cancellation-token cancellation-token
                                                       :timeout timeout)
                                   (format nil "MCP ~A result" method)))
             (array (%mcp-json-object-array result result-key
                                            (format nil "MCP ~A result" method))))
        (dolist (item (json-array-items array))
          (incf seen)
          (when (> seen 1000)
            (error 'mcp-protocol-error
                   :server-id (%mcp-server-id client)
                   :reason "MCP pagination exceeded 1000 items."))
          (push (funcall parser item) items))
        (incf pages)
        (let ((next (json-object-get result "nextCursor" nil)))
          (cond
            ((and next (stringp next) (plusp (length next)))
             (when (>= pages 32)
               (error 'mcp-protocol-error
                      :server-id (%mcp-server-id client)
                      :reason "MCP pagination exceeded 32 pages."))
             (setf cursor next))
            ((and next (not (null next)))
             (%data-error "MCP nextCursor must be a string."))
            (t (return (nreverse items)))))))))

(defun %mcp-parse-resource (object)
  (%json-object object "MCP resource")
  (let ((uri (%json-string (%json-object-required object "uri" "MCP resource")
                           "MCP resource uri"))
        (name (json-object-get object "name" nil))
        (description (json-object-get object "description" nil))
        (mime-type (json-object-get object "mimeType" nil)))
    (when (and name (not (stringp name)))
      (%data-error "MCP resource name must be a string."))
    (when (and description (not (stringp description)))
      (%data-error "MCP resource description must be a string."))
    (when (and mime-type (not (stringp mime-type)))
      (%data-error "MCP resource mimeType must be a string."))
    (list :uri uri :name name :description description :mime-type mime-type)))

(defun mcp-client-list-tools (client)
  "Discover all tools from CLIENT with pagination and schema validation."
  (check-type client <mcp-client>)
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (let ((tools
            (%mcp-list-pages
             client "tools/list" "tools"
             (lambda (object)
               (%parse-remote-tool (%mcp-server-id client) object)))))
      (setf (%mcp-client-tools-cache client) tools)
      tools)))

(defun %mcp-parse-tool-result (client tool-name result)
  (let* ((object (%json-object result (format nil "MCP tool ~A result" tool-name)))
         (is-error (let ((flag (json-object-get object "isError" :false)))
                     (cond
                       ((or (eq flag :true) (eq flag t)) t)
                       ((or (eq flag :false) (eq flag nil) (eq flag :null)) nil)
                       (t (%data-error "MCP tool result isError must be boolean.")))))
         (content-array (%mcp-json-object-array
                         object "content" (format nil "MCP tool ~A result" tool-name)))
         (parts '())
         (total-bytes 0))
    (flet ((push-part (text)
             (incf total-bytes (%utf8-length text))
             (when (> total-bytes +integration-max-result-bytes+)
               (error 'mcp-payload-too-large
                      :reason (format nil "MCP tool ~A output exceeds ~D bytes."
                                      tool-name +integration-max-result-bytes+)))
             (push text parts)))
      (dolist (item (json-array-items content-array))
        (%json-object item "MCP content item")
        (let ((type (%json-string (%json-object-required item "type" "MCP content item")
                                  "MCP content type")))
          (cond
            ((string= type "text")
             (push-part (%json-string (%json-object-required item "text" "MCP text content")
                                      "MCP text content" :allow-empty t)))
            ((string= type "resource")
             (let* ((resource (%json-object (%json-object-required item "resource" "MCP resource content")
                                             "MCP resource content"))
                    (uri (%json-string (%json-object-required resource "uri" "MCP resource")
                                       "MCP resource uri"))
                    (text (json-object-get resource "text" nil))
                    (blob (json-object-get resource "blob" nil)))
               (cond
                 ((stringp text) (push-part (format nil "[resource ~A]~%~A" uri text)))
                 ((stringp blob)
                  (push-part (format nil "[resource ~A: binary ~D base64 bytes]" uri (length blob))))
                 (t (%data-error "MCP resource content requires text or blob.")))))
            ((string= type "resource_link")
             (let ((uri (%json-string (%json-object-required item "uri" "MCP resource link")
                                      "MCP resource link uri"))
                   (name (json-object-get item "name" nil)))
               (push-part (format nil "[resource link ~A~@[ (~A)~]]"
                                  uri (and (stringp name) name)))))
            ((or (string= type "image") (string= type "audio"))
             (let ((mime (json-object-get item "mimeType" "application/octet-stream"))
                   (data (json-object-get item "data" nil)))
               (push-part (format nil "[~A ~A: ~D base64 characters]"
                                  type (if (stringp mime) mime "application/octet-stream")
                                  (if (stringp data) (length data) 0)))))
            (t
             (push-part (format nil "[unsupported MCP content type ~A]" type)))))))
    (when is-error
      (let ((text (if parts (format nil "~{~A~^~%~}" (nreverse parts)) "MCP tool reported an error.")))
        (error 'mcp-tool-error
               :server-id (%mcp-server-id client)
               :tool-name tool-name
               :reason (subseq text 0 (min 1024 (length text))))))
    (cond
      (parts (format nil "~{~A~^~%~}" (nreverse parts)))
      ((json-object-has-key-p object "structuredContent")
       (let ((text (%encode-json (json-object-get object "structuredContent"))))
         (%ensure-payload-size text +integration-max-result-bytes+
                               (format nil "MCP tool ~A output" tool-name))
         text))
      (t ""))))

(defun mcp-client-call-tool (client tool-name arguments
                                     &key cancellation-token timeout)
  "Call MCP TOOL-NAME with JSON ARGUMENTS and return projected text content."
  (check-type client <mcp-client>)
  (unless (and (stringp tool-name) (plusp (length tool-name)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP tool name must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (let* ((arguments (%mcp-coerce-object arguments "MCP tool arguments"))
         (params (make-json-object
                  (list (cons "name" tool-name)
                        (cons "arguments" arguments)))))
    (let ((result (mcp-client-request client "tools/call" params
                                      :cancellation-token cancellation-token
                                      :timeout timeout)))
      (%with-mcp-errors (client)
        (%mcp-parse-tool-result client tool-name result)))))

(defun mcp-client-list-resources (client &key cancellation-token timeout)
  "List MCP resources from CLIENT, with pagination and validation."
  (check-type client <mcp-client>)
  (%mcp-ensure-initialized client)
  (%mcp-list-pages client "resources/list" "resources" #'%mcp-parse-resource
                   :cancellation-token cancellation-token
                   :timeout timeout))

(defun mcp-client-read-resource (client uri &key cancellation-token timeout)
  "Read MCP resource URI and return its textual content."
  (check-type client <mcp-client>)
  (unless (and (stringp uri) (plusp (length uri)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP resource URI must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (let* ((params (make-json-object (list (cons "uri" uri))))
           (result (%json-object (mcp-client-request client "resources/read" params
                                                     :cancellation-token cancellation-token
                                                     :timeout timeout)
                                 "MCP resources/read result"))
           (contents (%mcp-json-object-array result "contents" "MCP resources/read result"))
           (parts '())
           (total-bytes 0))
      (dolist (item (json-array-items contents))
        (%json-object item "MCP resource content")
        (let ((item-uri (json-object-get item "uri" uri))
              (text (json-object-get item "text" nil))
              (blob (json-object-get item "blob" nil)))
          (when (and item-uri (not (stringp item-uri)))
            (%data-error "MCP resource content uri must be a string."))
          (let ((part
                  (cond
                    ((stringp text)
                     (format nil "[resource ~A]~%~A" (or item-uri uri) text))
                    ((stringp blob)
                     (format nil "[resource ~A: binary ~D base64 bytes]" (or item-uri uri) (length blob)))
                    (t (%data-error "MCP resource content requires text or blob.")))))
            (incf total-bytes (%utf8-length part))
            (when (> total-bytes +integration-max-result-bytes+)
              (error 'mcp-payload-too-large
                     :reason (format nil "MCP resource ~A exceeds ~D bytes."
                                     uri +integration-max-result-bytes+)))
            (push part parts))))
      (format nil "~{~A~^~%~}" (nreverse parts)))))
