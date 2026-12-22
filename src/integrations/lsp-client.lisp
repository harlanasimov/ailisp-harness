(in-package #:lisp-harness.integrations)

;;; LSP server configuration and Content-Length JSON-RPC client

(defclass <lsp-server-config> ()
  ((id :initarg :id :reader lsp-server-config-id)
   (command :initarg :command :reader lsp-server-config-command)
   (arguments :initarg :arguments :initform '() :reader lsp-server-config-arguments)
   (environment :initarg :environment :initform '() :reader lsp-server-config-environment)
   (working-directory :initarg :working-directory :reader lsp-server-config-working-directory)
   (language-id :initarg :language-id :initform "plaintext"
                :reader lsp-server-config-language-id)
   (workspace-roots :initarg :workspace-roots :reader lsp-server-config-workspace-roots)
   (timeout :initarg :timeout :reader lsp-server-config-timeout))
  (:documentation "Declarative LSP server configuration for a local stdio language server."))

(defun make-lsp-server-config (&key id command arguments environment working-directory
                                    (language-id "plaintext") workspace-roots
                                    (timeout +integration-default-timeout+))
  "Create and validate an <LSP-SERVER-CONFIG>."
  (validate-config-plist
   (default-config-schema-registry) :lsp-server
   (list :id id
         :command command
         :arguments arguments
         :environment environment
         :working-directory working-directory
         :language-id language-id
         :workspace-roots workspace-roots
         :timeout timeout)
   :error-function
   (lambda (control &rest arguments)
     (error 'invalid-integration-config
            :reason (apply #'format nil control arguments)))
   :validate-children t)
  (let* ((normalized-id (%normalize-integration-id id "LSP server"))
         (normalized-timeout (%normalize-timeout timeout "LSP request"))
         (args (%validate-string-list arguments "LSP arguments" :allow-empty t))
         (env (%normalize-environment environment)))
    (unless (and (stringp language-id)
                 (plusp (length language-id))
                 (not (position #\Null language-id)))
      (error 'invalid-integration-config
             :reason "LSP :LANGUAGE-ID must be a non-empty string."))
    (unless (and (stringp command) (plusp (length command)))
      (error 'invalid-integration-config
             :reason "LSP configuration requires :COMMAND."))
    (let* ((command-path (%canonical-existing-file command "LSP command"))
           (directory (%canonical-directory (or working-directory (uiop:getcwd))
                                            "LSP working directory"))
           (roots (if workspace-roots
                      (mapcar (lambda (root)
                                (%canonical-directory root "LSP workspace root"))
                              (%validate-string-list workspace-roots
                                                     "LSP workspace roots"))
                      (list directory))))
      (make-instance '<lsp-server-config>
                     :id normalized-id
                     :command (namestring command-path)
                     :arguments args
                     :environment env
                     :working-directory directory
                     :language-id language-id
                     :workspace-roots roots
                     :timeout normalized-timeout))))

(defclass <lsp-client> ()
  ((config :initarg :config :reader %lsp-client-config)
   (process :initform nil :accessor %lsp-client-process)
   (closed-p :initform nil :accessor %lsp-client-closed-p)
   (initialized-p :initform nil :accessor %lsp-client-initialized-p-slot)
   (next-id :initform 0 :accessor %lsp-client-next-id)
   (mutex :initarg :mutex :initform nil :accessor %lsp-client-mutex)
   (capabilities :initform nil :accessor lsp-client-capabilities)
   (server-info :initform nil :accessor lsp-client-server-info)
   (open-documents :initform (make-hash-table :test #'equal)
                   :reader %lsp-client-open-documents))
  (:documentation "LSP JSON-RPC client over a local Content-Length framed subprocess."))

(defun make-lsp-client (config)
  "Create an <LSP-CLIENT> for CONFIG."
  (check-type config <lsp-server-config>)
  (make-instance '<lsp-client>
                 :config config
                 :mutex #+sb-thread (sb-thread:make-mutex :name "lsp-client")))

(defun lsp-client-initialized-p (client)
  (check-type client <lsp-client>)
  (%lsp-client-initialized-p-slot client))

(defun %lsp-server-id (client)
  (lsp-server-config-id (%lsp-client-config client)))

#+sb-thread
(defmacro %with-lsp-client-lock ((client) &body body)
  `(sb-thread:with-mutex ((%lsp-client-mutex ,client)) ,@body))

#-sb-thread
(defmacro %with-lsp-client-lock ((client) &body body)
  `(progn ,client ,@body))

(defmacro %with-lsp-errors ((client) &body body)
  `(handler-case
       (progn ,@body)
     (lsp-error (condition) (error condition))
     (integration-payload-too-large (condition)
       (error 'lsp-payload-too-large
              :reason (integration-error-reason condition)))
     (integration-timeout (condition)
       (error 'lsp-timeout
              :reason (integration-error-reason condition)))
     (integration-cancelled (condition)
       (error 'lsp-cancelled
              :reason (integration-error-reason condition)))
     (data-validation-error (condition)
       (error 'lsp-protocol-error
              :server-id (%lsp-server-id ,client)
              :reason (integration-error-reason condition)))
     (integration-error (condition)
       (error 'lsp-transport-error
              :server-id (%lsp-server-id ,client)
              :reason (integration-error-reason condition)))
     (error (condition)
       (error 'lsp-transport-error
              :server-id (%lsp-server-id ,client)
              :reason (princ-to-string condition)))))

(defun lsp-client-connect (client)
  "Launch CLIENT's configured language server process if not already running."
  (check-type client <lsp-client>)
  (when (%lsp-client-closed-p client)
    (error 'lsp-transport-error
           :server-id (%lsp-server-id client)
           :reason "LSP client is closed."))
  (unless (%lsp-client-process client)
    (let ((config (%lsp-client-config client)))
      (handler-case
          (setf (%lsp-client-process client)
                (start-integration-process
                 :command (lsp-server-config-command config)
                 :arguments (lsp-server-config-arguments config)
                 :working-directory (lsp-server-config-working-directory config)
                 :environment (lsp-server-config-environment config)))
        (integration-error (condition)
          (error 'lsp-transport-error
                 :server-id (%lsp-server-id client)
                 :reason (integration-error-reason condition))))))
  client)

(defun lsp-client-close (client)
  "Shut down and close CLIENT's language server process."
  (check-type client <lsp-client>)
  (when (%lsp-client-process client)
    (when (and (%lsp-client-initialized-p-slot client)
               (integration-process-alive-p (%lsp-client-process client)))
      (ignore-errors
        (let ((deadline (%deadline-from-timeout 0.5)))
          (%lsp-write-message
           client
           (make-json-object
            (list (cons "jsonrpc" "2.0")
                  (cons "id" (incf (%lsp-client-next-id client)))
                  (cons "method" "shutdown")
                  (cons "params" :null)))
           :deadline deadline)
          (%lsp-write-message
           client
           (make-json-object
            (list (cons "jsonrpc" "2.0")
                  (cons "method" "exit")))
           :deadline deadline))))
    (integration-process-close (%lsp-client-process client))
    (setf (%lsp-client-process client) nil))
  (setf (%lsp-client-closed-p client) t
        (%lsp-client-initialized-p-slot client) nil)
  client)

(defun %lsp-current-deadline (client timeout)
  (let ((effective (or timeout
                       (lsp-server-config-timeout (%lsp-client-config client)))))
    (%deadline-from-timeout effective)))

(defun %lsp-empty-object ()
  (make-json-object nil))

(defun %lsp-coerce-object (value context)
  (cond
    ((null value) (%lsp-empty-object))
    ((json-object-p value) value)
    ((and (%plist-p value)
          (loop for (key nil) on value by #'cddr always (symbolp key)))
     (%data->json value))
    (t (%data-error "~A must be a JSON object or property list, got ~S." context value))))

(defun %lsp-write-message (client object &key deadline cancellation-token)
  (let ((process (%lsp-client-process client)))
    (unless process
      (error 'lsp-transport-error
             :server-id (%lsp-server-id client)
             :reason "LSP client is not connected."))
    (%process-write-lsp-message
     process (%encode-json object)
     :deadline deadline
     :cancellation-token cancellation-token
     :timeout-condition 'lsp-timeout
     :cancel-condition 'lsp-cancelled)))

(defun %lsp-jsonrpc-error (client error-object)
  (%json-object error-object "LSP JSON-RPC error")
  (let* ((code-value (json-object-get error-object "code" nil))
         (message-value (json-object-get error-object "message" nil))
         (data-value (json-object-get error-object "data" nil)))
    (unless (integerp code-value)
      (%data-error "LSP JSON-RPC error code must be an integer."))
    (unless (stringp message-value)
      (%data-error "LSP JSON-RPC error message must be a string."))
    (signal 'lsp-json-rpc-error
            :server-id (%lsp-server-id client)
            :code code-value
            :message message-value
            :data (%json->data data-value)
            :reason (format nil "JSON-RPC error ~D: ~A" code-value message-value))))

(defun %lsp-send-cancel (client request-id &optional reason)
  (declare (ignore reason))
  (ignore-errors
    (when (and (%lsp-client-process client)
               (integration-process-alive-p (%lsp-client-process client)))
      (%lsp-write-message
       client
       (make-json-object
        (list (cons "jsonrpc" "2.0")
              (cons "method" "$/cancelRequest")
              (cons "params" (make-json-object
                              (list (cons "id" request-id))))))
       :deadline (%deadline-from-timeout 0.2)))))

(defun %lsp-apply-edit-result (client params apply-edit-handler)
  (declare (ignore client))
  (let ((edit (and (json-object-p params)
                   (json-object-get params "edit" :missing))))
    (cond
      ((or (not (json-object-p edit)) (eq edit :missing))
       (make-json-object (list (cons "applied" :false)
                               (cons "failureReason" "LSP applyEdit params require an edit object."))))
      ((null apply-edit-handler)
       (make-json-object (list (cons "applied" :false)
                               (cons "failureReason"
                                     "Client did not authorize server-initiated workspace edits."))))
      (t
       (handler-case
           (let ((result (funcall apply-edit-handler edit)))
             (let ((applied (and (listp result) (getf result :applied)))
                   (failure (and (listp result) (getf result :failure-reason))))
               (make-json-object
                (append (list (cons "applied" (if applied :true :false)))
                        (when (and failure (stringp failure) (plusp (length failure)))
                          (list (cons "failureReason"
                                      (subseq (redact-secret failure nil)
                                              0 (min 512 (length failure))))))))))
         (error (condition)
           (let ((reason (format nil "LSP applyEdit handler failed: ~A" condition)))
             (make-json-object
              (list (cons "applied" :false)
                    (cons "failureReason" (subseq reason 0 (min 512 (length reason)))))))))))))

(defun %lsp-workspace-folders-result (client)
  (let ((roots (lsp-server-config-workspace-roots (%lsp-client-config client))))
    (make-json-array
     (mapcar (lambda (root)
               (let ((name (pathname-name root)))
                 (make-json-object
                  (list (cons "uri" (%pathname->file-uri root))
                        (cons "name" (if name (namestring name) "workspace"))))))
             roots))))

(defun %lsp-response-server-request (client message deadline cancellation-token
                                            apply-edit-handler)
  (let ((id (json-object-get message "id"))
        (method (json-object-get message "method"))
        (params (json-object-get message "params" nil)))
    (when (and id (stringp method))
      (let ((result
              (cond
                ((string= method "workspace/configuration")
                 (let ((items (and (json-object-p params)
                                   (json-object-get params "items" nil))))
                   (if (json-array-p items)
                       (make-json-array
                        (loop repeat (length (json-array-items items))
                              collect :null))
                       (make-json-array nil))))
                ((string= method "workspace/applyEdit")
                 (%lsp-apply-edit-result client params apply-edit-handler))
                ((string= method "workspace/workspaceFolders")
                 (%lsp-workspace-folders-result client))
                ((string= method "client/registerCapability")
                 (make-json-object nil))
                ((string= method "client/unregisterCapability")
                 (make-json-object nil))
                ((string= method "window/workDoneProgress/create")
                 :null)
                (t :null))))
        (%lsp-write-message
         client
         (make-json-object (list (cons "jsonrpc" "2.0")
                                 (cons "id" id)
                                 (cons "result" result)))
         :deadline deadline
         :cancellation-token cancellation-token))
      t)))

(defun %lsp-read-response (client request-id deadline cancellation-token
                                  apply-edit-handler)
  (let ((process (%lsp-client-process client)))
    (unless process
      (error 'lsp-transport-error
             :server-id (%lsp-server-id client)
             :reason "LSP client is not connected."))
    (loop
      (let ((text (%process-read-lsp-message
                   process
                   :deadline deadline
                   :cancellation-token cancellation-token
                   :timeout-condition 'lsp-timeout
                   :cancel-condition 'lsp-cancelled)))
        (when (null text)
          (error 'lsp-transport-error
                 :server-id (%lsp-server-id client)
                 :reason "LSP server closed its output stream."))
        (let ((message (%decode-json text)))
          (%json-object message "LSP JSON-RPC message")
          (let ((method (json-object-get message "method" nil))
                (id (json-object-get message "id" nil)))
            (cond
              ((and method (not (%json-null-p id)))
               (%lsp-response-server-request client message deadline cancellation-token
                                             apply-edit-handler))
              (method nil)
              ((and id (eql id request-id))
               (return
                 (let ((error-object (json-object-get message "error" nil)))
                   (when (and error-object (not (%json-null-p error-object)))
                     (%lsp-jsonrpc-error client error-object))
                   (json-object-get message "result" :null))))
              (t nil))))))))

(defun %lsp-request-unlocked (client method params &key cancellation-token timeout
                                                         apply-edit-handler)
  (lsp-client-connect client)
  (let* ((deadline (%lsp-current-deadline client timeout))
         (params (%lsp-coerce-object params (format nil "LSP ~A params" method)))
         (request-id (incf (%lsp-client-next-id client)))
         (payload (make-json-object
                   (list (cons "jsonrpc" "2.0")
                         (cons "id" request-id)
                         (cons "method" method)
                         (cons "params" params)))))
    (handler-case
        (progn
          (%lsp-write-message client payload
                              :deadline deadline
                              :cancellation-token cancellation-token)
          (%lsp-read-response client request-id deadline cancellation-token
                              apply-edit-handler))
      (lsp-timeout (condition)
        (%lsp-send-cancel client request-id "request timed out")
        (error condition))
      (lsp-cancelled (condition)
        (%lsp-send-cancel client request-id "request cancelled")
        (error condition)))))

(defun lsp-client-request (client method params &key cancellation-token timeout
                                                         apply-edit-handler)
  "Send one JSON-RPC request to CLIENT and return its decoded result value."
  (check-type client <lsp-client>)
  (unless (and (stringp method) (plusp (length method)))
    (error 'lsp-protocol-error
           :server-id (%lsp-server-id client)
           :reason "LSP method must be a non-empty string."))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-request-unlocked client method params
                             :cancellation-token cancellation-token
                             :timeout timeout
                             :apply-edit-handler apply-edit-handler))))

(defun lsp-client-notify (client method params &key cancellation-token timeout)
  "Send one JSON-RPC notification to CLIENT."
  (check-type client <lsp-client>)
  (unless (and (stringp method) (plusp (length method)))
    (error 'lsp-protocol-error
           :server-id (%lsp-server-id client)
           :reason "LSP notification method must be a non-empty string."))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (lsp-client-connect client)
      (let* ((deadline (%lsp-current-deadline client timeout))
             (params (%lsp-coerce-object params (format nil "LSP ~A params" method))))
        (%lsp-write-message
         client
         (make-json-object (list (cons "jsonrpc" "2.0")
                                 (cons "method" method)
                                 (cons "params" params)))
         :deadline deadline
         :cancellation-token cancellation-token))))
  client)

(defun %lsp-initialize-params (client)
  (let* ((config (%lsp-client-config client))
         (roots (lsp-server-config-workspace-roots config))
         (root (first roots))
         (capabilities
           (make-json-object
            (list
             (cons "general"
                   (make-json-object
                    (list (cons "positionEncodings"
                                (make-json-array (list "utf-16"))))))
             (cons "workspace"
                   (make-json-object
                    (list (cons "symbol" (make-json-object nil))
                          (cons "applyEdit" :true)
                          (cons "workspaceEdit"
                                (make-json-object
                                 (list (cons "documentChanges" :true))))
                          (cons "workspaceFolders" :true)
                          (cons "configuration" :true))))
             (cons "window"
                   (make-json-object (list (cons "workDoneProgress" :true))))
             (cons "textDocument"
                   (make-json-object
                    (list
                     (cons "synchronization"
                           (make-json-object
                            (list (cons "dynamicRegistration" :false)
                                  (cons "willSave" :false)
                                  (cons "willSaveWaitUntil" :false)
                                  (cons "didSave" :false))))
                     (cons "definition" (make-json-object nil))
                     (cons "references" (make-json-object nil))
                     (cons "documentSymbol"
                           (make-json-object
                            (list (cons "hierarchicalDocumentSymbolSupport" :true))))
                     (cons "diagnostic" (make-json-object nil))
                     (cons "formatting" (make-json-object nil))
                     (cons "rename"
                           (make-json-object (list (cons "prepareSupport" :false))))
                     (cons "codeAction"
                           (make-json-object
                            (list
                             (cons "codeActionLiteralSupport"
                                   (make-json-object
                                    (list
                                     (cons "codeActionKind"
                                           (make-json-object
                                            (list
                                             (cons "valueSet"
                                                   (make-json-array
                                                    (list "" "quickfix" "refactor"
                                                          "refactor.extract" "refactor.inline"
                                                          "refactor.rewrite" "source"
                                                          "source.organizeImports"))))))))))))
                     (cons "publishDiagnostics"
                           (make-json-object
                            (list (cons "relatedInformation" :true)))))))))))
    (make-json-object
     (list
      (cons "processId" :null)
      (cons "clientInfo"
            (make-json-object
             (list (cons "name" "lisp-harness")
                   (cons "version" "0.1.0"))))
      (cons "rootUri" (if root (%pathname->file-uri root) :null))
      (cons "workspaceFolders"
            (if roots
                (make-json-array
                 (mapcar (lambda (root)
                           (make-json-object
                            (list (cons "uri" (%pathname->file-uri root))
                                  (cons "name"
                                        (let ((name (pathname-name root)))
                                          (if name (namestring name) "workspace"))))))
                         roots))
                (make-json-array nil)))
      (cons "capabilities" capabilities)))))

(defun lsp-client-initialize (client)
  "Initialize CLIENT by negotiating LSP capabilities and sending initialized."
  (check-type client <lsp-client>)
  (%with-lsp-client-lock (client)
    (when (%lsp-client-initialized-p-slot client)
      (return-from lsp-client-initialize client))
    (%with-lsp-errors (client)
      (let ((result (%lsp-request-unlocked
                     client "initialize" (%lsp-initialize-params client))))
        (let ((object (%json-object result "LSP initialize result")))
          (let ((capabilities (json-object-get object "capabilities" nil))
                (server-info (json-object-get object "serverInfo" nil)))
            (when (and capabilities (not (json-object-p capabilities)))
              (%data-error "LSP initialize capabilities must be a JSON object."))
            (when (and server-info (not (json-object-p server-info)))
              (%data-error "LSP initialize serverInfo must be a JSON object."))
            (setf (lsp-client-capabilities client) (%json->data capabilities)
                  (lsp-client-server-info client) (%json->data server-info))))
        (%lsp-write-message
         client
         (make-json-object
          (list (cons "jsonrpc" "2.0")
                (cons "method" "initialized")
                (cons "params" (make-json-object nil))))
         :deadline (%lsp-current-deadline client nil))
        (setf (%lsp-client-initialized-p-slot client) t))))
  client)

(defun %lsp-ensure-initialized (client)
  (unless (%lsp-client-initialized-p-slot client)
    (lsp-client-initialize client))
  client)

(defun %lsp-check-result-bytes (client text)
  (let ((bytes (length (sb-ext:string-to-octets text :external-format :utf-8))))
    (when (> bytes +integration-max-result-bytes+)
      (error 'lsp-payload-too-large
             :server-id (%lsp-server-id client)
             :reason (format nil "LSP result of ~D bytes exceeds the integration limit ~D."
                             bytes +integration-max-result-bytes+))))
  text)

(defun %lsp-position-json (value context)
  (%json-object value context)
  (let ((line (json-object-get value "line" nil))
        (character (json-object-get value "character" nil)))
    (unless (and (integerp line) (>= line 0))
      (%data-error "~A line must be a nonnegative integer." context))
    (unless (and (integerp character) (>= character 0))
      (%data-error "~A character must be a nonnegative integer." context))
    (make-json-object (list (cons "line" line)
                            (cons "character" character)))))

(defun %lsp-range-json (value context)
  (%json-object value context)
  (let ((start (json-object-get value "start" nil))
        (end (json-object-get value "end" nil)))
    (unless (and start end)
      (%data-error "~A must contain start and end positions." context))
    (make-json-object
     (list (cons "start" (%lsp-position-json start (format nil "~A start" context)))
           (cons "end" (%lsp-position-json end (format nil "~A end" context)))))))

(defun %lsp-location-json (value context)
  (%json-object value context)
  (let ((uri (or (json-object-get value "uri" nil)
                 (json-object-get value "targetUri" nil)))
        (range (or (json-object-get value "range" nil)
                   (json-object-get value "targetRange" nil))))
    (unless (and (stringp uri) (plusp (length uri)))
      (%data-error "~A must contain a non-empty uri or targetUri." context))
    (unless range
      (%data-error "~A must contain a range or targetRange." context))
    (make-json-object (list (cons "uri" uri)
                            (cons "range" (%lsp-range-json range context))))))

(defun %lsp-locations-json (value)
  (cond
    ((or (null value) (eq value :null))
     (make-json-array nil))
    ((json-object-p value)
     (make-json-array (list (%lsp-location-json value "LSP location"))))
    ((json-array-p value)
     (make-json-array
      (loop for item in (json-array-items value)
            for index from 0
            collect (%lsp-location-json item
                                        (format nil "LSP location ~D" index)))))
    (t (%data-error "LSP locations result must be null, an object, or an array."))))

(defun %lsp-document-symbol-json (value depth)
  (when (> depth 32)
    (%data-error "LSP document symbol nesting exceeds 32."))
  (%json-object value "LSP document symbol")
  (let ((name (json-object-get value "name" nil))
        (kind (json-object-get value "kind" nil))
        (range (json-object-get value "range" nil))
        (selection (json-object-get value "selectionRange" nil))
        (detail (json-object-get value "detail" nil))
        (children (json-object-get value "children" nil))
        (location (json-object-get value "location" nil)))
    (unless (stringp name)
      (%data-error "LSP symbol name must be a string."))
    (unless (integerp kind)
      (%data-error "LSP symbol kind must be an integer."))
    (unless range
      (%data-error "LSP symbol must include range."))
    (unless (or selection location)
      (%data-error "LSP symbol must include selectionRange or location."))
    (unless (or (null detail) (stringp detail))
      (%data-error "LSP symbol detail must be a string."))
    (make-json-object
     (append
      (list (cons "name" name)
            (cons "kind" kind)
            (cons "range" (%lsp-range-json range "LSP symbol range")))
      (when detail (list (cons "detail" detail)))
      (when selection
        (list (cons "selectionRange"
                    (%lsp-range-json selection "LSP symbol selectionRange"))))
      (when location
        (list (cons "location" (%lsp-location-json location "LSP symbol location"))))
      (when (json-array-p children)
        (list (cons "children"
                    (make-json-array
                     (loop for child in (json-array-items children)
                           for index from 0
                           collect (%lsp-document-symbol-json
                                    child (1+ depth)))))))))))

(defun %lsp-document-symbols-json (value)
  (cond
    ((or (null value) (eq value :null)) (make-json-array nil))
    ((json-array-p value)
     (make-json-array
      (loop for item in (json-array-items value)
            for index from 0
            collect (%lsp-document-symbol-json item index))))
    (t (%data-error "LSP document symbols result must be an array or null."))))

(defun %lsp-workspace-symbol-json (value index)
  (%json-object value (format nil "LSP workspace symbol ~D" index))
  (let ((name (json-object-get value "name" nil))
        (kind (json-object-get value "kind" nil))
        (location (json-object-get value "location" nil))
        (container (json-object-get value "containerName" nil)))
    (when (and location (not (json-object-p location)))
      (%data-error "LSP workspace symbol location must be an object."))
    (unless (and (stringp name) (integerp kind))
      (%data-error "LSP workspace symbol requires string name and integer kind."))
    (unless (or (null container) (stringp container))
      (%data-error "LSP workspace symbol containerName must be a string."))
    (make-json-object
     (append
      (list (cons "name" name) (cons "kind" kind))
      (when location
        (list (cons "location" (%lsp-location-json location "LSP workspace symbol location"))))
      (when container (list (cons "containerName" container)))))))

(defun %lsp-workspace-symbols-json (value)
  (cond
    ((or (null value) (eq value :null)) (make-json-array nil))
    ((json-array-p value)
     (make-json-array
      (loop for item in (json-array-items value)
            for index from 0
            collect (%lsp-workspace-symbol-json item index))))
    (t (%data-error "LSP workspace symbols result must be an array or null."))))

(defun %lsp-diagnostic-json (value index)
  (%json-object value (format nil "LSP diagnostic ~D" index))
  (let ((range (json-object-get value "range" nil))
        (message (json-object-get value "message" nil))
        (severity (json-object-get value "severity" nil))
        (source (json-object-get value "source" nil))
        (code (json-object-get value "code" nil)))
    (unless range
      (%data-error "LSP diagnostic must include range."))
    (unless (stringp message)
      (%data-error "LSP diagnostic message must be a string."))
    (when (and severity (not (integerp severity)))
      (%data-error "LSP diagnostic severity must be an integer."))
    (when (and source (not (stringp source)))
      (%data-error "LSP diagnostic source must be a string."))
    (when (and code (not (or (stringp code) (integerp code))))
      (%data-error "LSP diagnostic code must be a string or integer."))
    (make-json-object
     (append
      (list (cons "range" (%lsp-range-json range "LSP diagnostic range"))
            (cons "message" message))
      (when severity (list (cons "severity" severity)))
      (when source (list (cons "source" source)))
      (when code (list (cons "code" code)))))))

(defun %lsp-diagnostics-json (value)
  (cond
    ((or (null value) (eq value :null))
     (make-json-object (list (cons "diagnostics" (make-json-array nil)))))
    ((json-object-p value)
     (let ((items (json-object-get value "items" nil))
           (kind (json-object-get value "kind" nil)))
       (unless (json-array-p items)
         (%data-error "LSP diagnostic report must contain an items array."))
       (when (and kind (not (stringp kind)))
         (%data-error "LSP diagnostic report kind must be a string."))
       (make-json-object
        (append
         (when kind (list (cons "kind" kind)))
         (list (cons "diagnostics"
                     (make-json-array
                      (loop for item in (json-array-items items)
                            for index from 0
                            collect (%lsp-diagnostic-json item index)))))))))
    (t (%data-error "LSP diagnostics result must be an object or null."))))

(defun %lsp-text-document-params (path)
  (make-json-object
   (list (cons "textDocument"
               (make-json-object
                (list (cons "uri" (%pathname->file-uri path))))))))

(defun %lsp-position-params (path line character)
  (make-json-object
   (list (cons "textDocument"
               (make-json-object
                (list (cons "uri" (%pathname->file-uri path)))))
         (cons "position"
               (make-json-object (list (cons "line" line)
                                       (cons "character" character)))))))

(defun %lsp-require-position (line character)
  (unless (and (integerp line) (>= line 0))
    (%data-error "LSP line must be a nonnegative integer, got ~S." line))
  (unless (and (integerp character) (>= character 0))
    (%data-error "LSP character must be a nonnegative integer, got ~S." character)))

(defun lsp-client-definition (client path line character
                                     &key cancellation-token timeout)
  "Return JSON for LSP definitions at PATH LINE CHARACTER."
  (check-type client <lsp-client>)
  (%lsp-require-position line character)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "textDocument/definition"
                      (%lsp-position-params path line character)
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "locations" (%lsp-locations-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-references (client path line character &key include-declaration
                                                                 cancellation-token timeout)
  "Return JSON for LSP references at PATH LINE CHARACTER."
  (check-type client <lsp-client>)
  (%lsp-require-position line character)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((params
               (make-json-object
                (list (cons "textDocument"
                            (make-json-object
                             (list (cons "uri" (%pathname->file-uri path)))))
                      (cons "position"
                            (make-json-object (list (cons "line" line)
                                                    (cons "character" character))))
                      (cons "context"
                            (make-json-object
                             (list (cons "includeDeclaration"
                                         (if include-declaration :true :false))))))))
             (result (%lsp-request-unlocked
                      client "textDocument/references" params
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "locations" (%lsp-locations-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-document-symbols (client path &key cancellation-token timeout)
  "Return JSON for LSP document symbols in PATH."
  (check-type client <lsp-client>)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "textDocument/documentSymbol"
                      (%lsp-text-document-params path)
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "symbols" (%lsp-document-symbols-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-workspace-symbols (client query &key cancellation-token timeout)
  "Return JSON for LSP workspace symbols matching QUERY."
  (check-type client <lsp-client>)
  (unless (stringp query)
    (%data-error "LSP workspace symbol query must be a string."))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "workspace/symbol"
                      (make-json-object (list (cons "query" query)))
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "symbols" (%lsp-workspace-symbols-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-diagnostics (client path &key cancellation-token timeout)
  "Return JSON for LSP pull diagnostics of PATH."
  (check-type client <lsp-client>)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "textDocument/diagnostic"
                      (%lsp-text-document-params path)
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json (%lsp-diagnostics-json result))))
        (%lsp-check-result-bytes client json)))))
