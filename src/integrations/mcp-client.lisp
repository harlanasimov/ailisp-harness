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

(defun %normalize-mcp-policy (value description allowed)
  (let ((policy (cond
                  ((keywordp value) value)
                  ((stringp value) (intern (string-upcase (substitute #\- #\_ value)) :keyword))
                  ((symbolp value) (intern (string-upcase (substitute #\- #\_ (symbol-name value))) :keyword))
                  (t nil))))
    (unless (member policy allowed :test #'eq)
      (error 'invalid-integration-config
             :reason (format nil "~A must be one of ~{~S~^, ~}, got ~S."
                             description allowed value)))
    policy))

(defun %mcp-root-entry (root)
  (let* ((source (cond
                   ((pathnamep root) root)
                   ((stringp root)
                    (when (position #\Null root)
                      (error 'invalid-integration-config
                             :reason "MCP root must not contain NUL characters."))
                    (if (uiop:string-prefix-p "file://" root)
                        (%file-uri->pathname root)
                        root))
                   (t (error 'invalid-integration-config
                             :reason (format nil "MCP root must be a string or pathname, got ~S." root)))))
         (directory (handler-case
                        (%canonical-directory source "MCP root")
                      (invalid-integration-config (condition) (error condition))
                      (data-validation-error (condition)
                        (error 'invalid-integration-config
                               :reason (integration-error-reason condition)))))
         (parts (pathname-directory directory))
         (name (or (and parts (car (last parts))) "root")))
    (list :uri (%pathname->file-uri directory)
          :name (if (stringp name) name (princ-to-string name)))))

(defun %normalize-mcp-roots (roots)
  (unless (or (null roots) (%proper-list-p roots))
    (error 'invalid-integration-config
           :reason "MCP :ROOTS must be a list of absolute directory paths or file URIs."))
  (when (> (length roots) 32)
    (error 'invalid-integration-config
           :reason "MCP :ROOTS supports at most 32 roots."))
  (let ((entries '())
        (seen (make-hash-table :test #'equal)))
    (dolist (root roots)
      (let ((entry (%mcp-root-entry root)))
        (unless (gethash (getf entry :uri) seen)
          (setf (gethash (getf entry :uri) seen) t)
          (push entry entries))))
    (nreverse entries)))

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
                                  :reader mcp-server-config-require-approval-for-writes-p)
   (authorization :initarg :authorization :initform nil
                  :reader mcp-server-config-authorization)
   (roots :initarg :roots :initform '()
          :reader mcp-server-config-roots)
   (sampling-policy :initarg :sampling-policy :initform :disabled
                    :reader mcp-server-config-sampling-policy)
   (sampling-max-tokens :initarg :sampling-max-tokens :initform 1024
                        :reader mcp-server-config-sampling-max-tokens)
   (elicitation-policy :initarg :elicitation-policy :initform :disabled
                       :reader mcp-server-config-elicitation-policy))
  (:documentation "Declarative MCP server configuration for stdio or Streamable HTTP."))

(defun make-mcp-server-config (&key id (transport :stdio) command arguments environment
                                     working-directory url headers
                                     (timeout +integration-default-timeout+)
                                     allow-tools deny-tools
                                     (tool-loading-policy :eager)
                                     (auto-approve-read-only-p t)
                                     (require-approval-for-writes-p t)
                                     authorization roots
                                     (sampling-policy :disabled)
                                     (sampling-max-tokens 1024)
                                     (elicitation-policy :disabled))
  "Create and validate an <MCP-SERVER-CONFIG>."
  (validate-config-plist
   (default-config-schema-registry) :mcp-server
   (list :id id
         :transport transport
         :command command
         :arguments arguments
         :environment environment
         :working-directory working-directory
         :url url
         :headers headers
         :timeout timeout
         :allow-tools allow-tools
         :deny-tools deny-tools
         :tool-loading-policy tool-loading-policy
         :auto-approve-read-only-p auto-approve-read-only-p
         :require-approval-for-writes-p require-approval-for-writes-p
         :authorization authorization
         :roots roots
         :sampling-policy sampling-policy
         :sampling-max-tokens sampling-max-tokens
         :elicitation-policy elicitation-policy)
   :error-function
   (lambda (control &rest arguments)
     (error 'invalid-integration-config
            :reason (apply #'format nil control arguments)))
   :validate-children t)
  (let* ((normalized-id (%normalize-integration-id id "MCP server"))
         (normalized-transport (%normalize-transport transport "MCP server"))
         (normalized-timeout (%normalize-timeout timeout "MCP request"))
         (allow (%validate-string-list allow-tools "MCP allow-tools" :allow-empty t))
         (deny (%validate-string-list deny-tools "MCP deny-tools" :allow-empty t))
         (policy (%normalize-loading-policy tool-loading-policy))
         (normalized-authorization (%normalize-mcp-authorization authorization))
         (normalized-roots (%normalize-mcp-roots roots))
         (normalized-sampling-policy (%normalize-mcp-policy
                                      sampling-policy "MCP sampling policy"
                                      '(:disabled :allow)))
         (normalized-elicitation-policy (%normalize-mcp-policy
                                         elicitation-policy "MCP elicitation policy"
                                         '(:disabled :ask))))
    (unless (member auto-approve-read-only-p '(t nil))
      (error 'invalid-integration-config
             :reason "MCP auto-approve-read-only-p must be T or NIL."))
    (unless (member require-approval-for-writes-p '(t nil))
      (error 'invalid-integration-config
             :reason "MCP require-approval-for-writes-p must be T or NIL."))
    (unless (and (integerp sampling-max-tokens)
                 (<= 1 sampling-max-tokens 32768))
      (error 'invalid-integration-config
             :reason "MCP sampling-max-tokens must be an integer in [1,32768]."))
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
       (when normalized-authorization
         (error 'invalid-integration-config
                :reason "MCP stdio configuration cannot specify :AUTHORIZATION (HTTP only)."))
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
                        :require-approval-for-writes-p require-approval-for-writes-p
                        :authorization nil
                        :roots normalized-roots
                        :sampling-policy normalized-sampling-policy
                        :sampling-max-tokens sampling-max-tokens
                        :elicitation-policy normalized-elicitation-policy)))
      (t
       (when command
         (error 'invalid-integration-config
                :reason "MCP HTTP configuration cannot specify :COMMAND."))
       (when arguments
         (error 'invalid-integration-config
                :reason "MCP HTTP configuration cannot specify :ARGUMENTS."))
       (let ((normalized-headers (%validate-header-alist headers)))
         (when (and normalized-authorization
                    (assoc "Authorization" normalized-headers :test #'string-equal))
           (error 'invalid-integration-config
                  :reason "MCP :HEADERS cannot include Authorization when :AUTHORIZATION is configured."))
         (make-instance '<mcp-server-config>
                        :id normalized-id
                        :transport normalized-transport
                        :url (%validate-http-url url "MCP HTTP")
                        :headers normalized-headers
                        :timeout normalized-timeout
                        :allow-tools allow
                        :deny-tools deny
                        :tool-loading-policy policy
                        :auto-approve-read-only-p auto-approve-read-only-p
                        :require-approval-for-writes-p require-approval-for-writes-p
                        :authorization normalized-authorization
                        :roots normalized-roots
                        :sampling-policy normalized-sampling-policy
                        :sampling-max-tokens sampling-max-tokens
                        :elicitation-policy normalized-elicitation-policy))))))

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
  "Create an <MCP-CLIENT> for CONFIG with optional transport, capability handlers, and auth."
  (check-type config <mcp-server-config>)
  (when (and http-transport (not (typep http-transport '<http-transport>)))
    (error 'invalid-integration-config
           :reason "MCP :HTTP-TRANSPORT must be NIL or an <HTTP-TRANSPORT>."))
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
             (not (typep authorization-provider '<mcp-authorization-provider>)))
    (error 'invalid-integration-config
           :reason "MCP :AUTHORIZATION-PROVIDER must be NIL or an <MCP-AUTHORIZATION-PROVIDER>."))
  (let ((provider (or authorization-provider
                      (and (mcp-server-config-authorization config)
                           (make-mcp-authorization-provider
                            (mcp-server-config-authorization config)
                            :server-id (mcp-server-config-id config)
                            :http-transport http-transport
                            :getenv getenv)))))
    (make-instance '<mcp-client>
                   :config config
                   :http-transport http-transport
                   :authorization-provider provider
                   :roots (copy-tree (mcp-server-config-roots config))
                   :sampling-handler sampling-handler
                   :elicitation-handler elicitation-handler
                   :mutex #+sb-thread (sb-thread:make-mutex :name "mcp-client"))))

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

(defvar *mcp-active-execution-context* nil
  "Dynamically bound tool execution context for server-initiated MCP requests.")

(defun %mcp-record-notification-unlocked (client message)
  (let* ((method (json-object-get message "method" nil))
         (params (json-object-get message "params" :null)))
    (when (and (stringp method) (plusp (length method)))
      (let ((entry (list :method method
                         :params (if (%json-null-p params)
                                     nil
                                     (%json->data params)))))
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
            :model-preferences (and model-preferences (%json->data model-preferences))))))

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

(defun %mcp-initialize-params (client)
  (let* ((config (%mcp-client-config client))
         (capabilities
           (append
            (list (cons "roots" (make-json-object (list (cons "listChanged" :true))))
                  (cons "resources" (make-json-object
                                     (list (cons "subscribe" :true)
                                           (cons "listChanged" :true))))
                  (cons "prompts" (make-json-object (list (cons "listChanged" :true)))))
            (when (and (eq (mcp-server-config-sampling-policy config) :allow)
                       (%mcp-client-sampling-handler client))
              (list (cons "sampling" (make-json-object nil))))
            (when (eq (mcp-server-config-elicitation-policy config) :ask)
              (list (cons "elicitation" (make-json-object nil)))))))
    (make-json-object
     (list (cons "protocolVersion" +mcp-protocol-version+)
           (cons "capabilities" (make-json-object capabilities))
           (cons "clientInfo"
                 (make-json-object
                  (list (cons "name" "lisp-harness")
                        (cons "version" "0.1.0"))))))))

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
                   client "initialize" (%mcp-initialize-params client))))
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


(defun mcp-client-roots (client)
  "Return a copy of CLIENT's configured MCP roots plist entries."
  (check-type client <mcp-client>)
  (copy-tree (%mcp-client-roots-slot client)))

(defun mcp-client-set-roots (client roots &key cancellation-token timeout)
  "Replace CLIENT's MCP roots, notify the server when initialized, and return the new roots."
  (check-type client <mcp-client>)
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

(defun mcp-client-notifications (client)
  "Return queued server notifications in chronological order without clearing them."
  (check-type client <mcp-client>)
  (%with-mcp-client-lock (client)
    (reverse (copy-list (%mcp-client-notification-queue client)))))

(defun mcp-client-clear-notifications (client)
  "Clear CLIENT's queued server notifications and return CLIENT."
  (check-type client <mcp-client>)
  (%with-mcp-client-lock (client)
    (setf (%mcp-client-notification-queue client) '()))
  client)

(defun mcp-client-poll-notifications (client &key cancellation-token timeout)
  "Drain and return queued notifications.

For stdio, a positive TIMEOUT sends a bounded MCP ping request to flush
pending input before collecting notifications; timeout/JSON-RPC method errors
are swallowed so polling remains best effort."
  (check-type client <mcp-client>)
  (let ((effective-timeout (or timeout 0)))
    (unless (and (realp effective-timeout)
                 (<= 0 effective-timeout)
                 (<= effective-timeout +integration-default-timeout+))
      (error 'mcp-protocol-error
             :server-id (%mcp-server-id client)
             :reason "MCP notification poll timeout must be a real in [0, default timeout]."))
    (when (and (plusp effective-timeout)
               (eq (mcp-server-config-transport (%mcp-client-config client)) :stdio))
      (%mcp-ensure-initialized client)
      (handler-case
          (%with-mcp-client-lock (client)
            (%mcp-request-unlocked client "ping" (%mcp-empty-object)
                                   :cancellation-token cancellation-token
                                   :timeout effective-timeout))
        (mcp-timeout () nil)
        (mcp-json-rpc-error () nil)))
    (%with-mcp-client-lock (client)
      (%mcp-take-notifications-unlocked client))))

(defun mcp-client-subscribe-resource (client uri &key cancellation-token timeout)
  "Subscribe to updates for resource URI on CLIENT."
  (check-type client <mcp-client>)
  (unless (and (stringp uri) (plusp (length uri)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP resource URI must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (mcp-client-request client "resources/subscribe"
                        (make-json-object (list (cons "uri" uri)))
                        :cancellation-token cancellation-token
                        :timeout timeout)
    (list :uri uri :subscribed t)))

(defun mcp-client-unsubscribe-resource (client uri &key cancellation-token timeout)
  "Unsubscribe from updates for resource URI on CLIENT."
  (check-type client <mcp-client>)
  (unless (and (stringp uri) (plusp (length uri)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP resource URI must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (mcp-client-request client "resources/unsubscribe"
                        (make-json-object (list (cons "uri" uri)))
                        :cancellation-token cancellation-token
                        :timeout timeout)
    (list :uri uri :subscribed nil)))

(defun %mcp-parse-prompt-argument (object)
  (%json-object object "MCP prompt argument")
  (let ((name (%json-string (%json-object-required object "name" "MCP prompt argument")
                            "MCP prompt argument name"))
        (description (json-object-get object "description" nil))
        (required (json-object-get object "required" nil)))
    (when (and description (not (stringp description)))
      (%data-error "MCP prompt argument description must be a string."))
    (when (and required (not (member required '(:true :false t nil) :test #'eq)))
      (%data-error "MCP prompt argument required must be boolean."))
    (list :name name
          :description description
          :required-p (%json-boolean-true-p required))))

(defun %mcp-parse-prompt (object)
  (%json-object object "MCP prompt")
  (let ((name (%json-string (%json-object-required object "name" "MCP prompt")
                            "MCP prompt name"))
        (description (json-object-get object "description" nil))
        (arguments (json-object-get object "arguments" nil)))
    (when (> (length name) 128)
      (%data-error "MCP prompt name exceeds 128 characters."))
    (when (and description (not (stringp description)))
      (%data-error "MCP prompt description must be a string."))
    (when arguments
      (%json-array arguments "MCP prompt arguments")
      (when (> (length (json-array-items arguments)) 100)
        (%data-error "MCP prompt has more than 100 arguments.")))
    (list :name name
          :description description
          :arguments (if arguments
                         (mapcar #'%mcp-parse-prompt-argument
                                 (json-array-items arguments))
                         '()))))

(defun mcp-client-list-prompts (client &key cancellation-token timeout)
  "List MCP prompt templates exposed by CLIENT with pagination and validation."
  (check-type client <mcp-client>)
  (%mcp-ensure-initialized client)
  (%with-mcp-errors (client)
    (%mcp-list-pages client "prompts/list" "prompts" #'%mcp-parse-prompt
                     :cancellation-token cancellation-token
                     :timeout timeout)))

(defun %mcp-prompt-arguments-object (arguments)
  (let ((object
          (cond
            ((null arguments) (%mcp-empty-object))
            ((json-object-p arguments) arguments)
            ((and (listp arguments)
                  (every (lambda (entry)
                           (and (consp entry)
                                (stringp (car entry))
                                (stringp (cdr entry))))
                         arguments))
             (make-json-object
              (loop for (key . value) in arguments
                    collect (cons key value))))
            ((and (listp arguments) (evenp (length arguments)))
             (%mcp-coerce-object arguments "MCP prompt arguments"))
            (t (%data-error "MCP prompt arguments must be an object or plist.")))))
    (unless (json-object-p object)
      (%data-error "MCP prompt arguments must be a JSON object."))
    (dolist (entry (json-object-entries object))
      (unless (and (stringp (car entry)) (stringp (cdr entry)))
        (%data-error "MCP prompt argument ~S must be a string." (car entry))))
    object))

(defun %mcp-project-prompt-item (item)
  (%json-object item "MCP prompt content item")
  (let ((type (%json-string (%json-object-required item "type" "MCP prompt content item")
                            "MCP prompt content type")))
    (cond
      ((string= type "text")
       (%json-string (%json-object-required item "text" "MCP prompt text content")
                     "MCP prompt text content" :allow-empty t))
      ((string= type "resource")
       (let* ((resource (%json-object (%json-object-required item "resource"
                                                             "MCP prompt resource content")
                                      "MCP prompt resource content"))
              (uri (%json-string (%json-object-required resource "uri" "MCP prompt resource")
                                 "MCP prompt resource uri"))
              (text (json-object-get resource "text" nil))
              (blob (json-object-get resource "blob" nil)))
         (cond
           ((stringp text) (format nil "[resource ~A]~%~A" uri text))
           ((stringp blob) (format nil "[resource ~A: binary ~D base64 bytes]" uri (length blob)))
           (t (%data-error "MCP prompt resource content requires text or blob.")))))
      ((string= type "resource_link")
       (let ((uri (%json-string (%json-object-required item "uri" "MCP prompt resource link")
                                "MCP prompt resource link uri"))
             (name (json-object-get item "name" nil)))
         (format nil "[resource link ~A~@[ (~A)~]]"
                 uri (and (stringp name) name))))
      ((or (string= type "image") (string= type "audio"))
       (let ((mime (json-object-get item "mimeType" "application/octet-stream"))
             (data (json-object-get item "data" nil)))
         (format nil "[~A ~A: ~D base64 characters]"
                 type (if (stringp mime) mime "application/octet-stream")
                 (if (stringp data) (length data) 0))))
      (t (format nil "[unsupported MCP content type ~A]" type)))))

(defun %mcp-prompt-content-text (content context)
  (cond
    ((json-object-p content) (%mcp-project-prompt-item content))
    ((json-array-p content)
     (format nil "~{~A~^~%~}"
             (loop for item in (json-array-items content)
                   collect (%mcp-project-prompt-item item))))
    ((stringp content) content)
    (t (%data-error "~A must be a string, content object, or array." context))))

(defun %mcp-project-prompt-result (prompt-name result)
  (let* ((object (%json-object result (format nil "MCP prompt ~A result" prompt-name)))
         (description (json-object-get object "description" nil))
         (messages (%mcp-json-object-array object "messages"
                                          (format nil "MCP prompt ~A result" prompt-name)))
         (parts '())
         (total 0))
    (when (and description (not (stringp description)))
      (%data-error "MCP prompt description must be a string."))
    (when description
      (let ((header (format nil "Prompt ~A: ~A" prompt-name description)))
        (incf total (%utf8-length header))
        (push header parts)))
    (dolist (item (json-array-items messages))
      (let* ((message (%json-object item "MCP prompt message"))
             (role (%json-string (%json-object-required message "role" "MCP prompt message")
                                 "MCP prompt message role"))
             (content (%mcp-prompt-content-text
                       (json-object-get message "content" nil)
                       "MCP prompt message content")))
        (unless (member role '("user" "assistant") :test #'string=)
          (%data-error "MCP prompt message role must be user or assistant."))
        (let ((text (format nil "[~A]~%~A" role content)))
          (incf total (%utf8-length text))
          (when (> total +integration-max-result-bytes+)
            (error 'mcp-payload-too-large
                   :reason (format nil "MCP prompt ~A output exceeds ~D bytes."
                                   prompt-name +integration-max-result-bytes+)))
          (push text parts))))
    (format nil "~{~A~^~%~%~}" (nreverse parts))))

(defun mcp-client-get-prompt (client name &key arguments cancellation-token timeout)
  "Fetch MCP prompt template NAME with string ARGUMENTS and return projected text."
  (check-type client <mcp-client>)
  (unless (and (stringp name) (plusp (length name)))
    (error 'mcp-protocol-error
           :server-id (%mcp-server-id client)
           :reason "MCP prompt name must be a non-empty string."))
  (%mcp-ensure-initialized client)
  (let ((args-object (%mcp-prompt-arguments-object arguments)))
    (%with-mcp-errors (client)
      (let* ((params (make-json-object
                      (list (cons "name" name)
                            (cons "arguments" args-object))))
             (result (mcp-client-request client "prompts/get" params
                                         :cancellation-token cancellation-token
                                         :timeout timeout)))
        (%mcp-project-prompt-result name result)))))
