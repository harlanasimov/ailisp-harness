(in-package #:ailh-integrations)

(register-default-config-domain :lsp-server
  :description "Declarative LSP stdio server configuration."
  :fields
  (list
        (config-field-spec :id :any :required-p t)
        (config-field-spec :command :path :required-p t)
        (config-field-spec :arguments :string-list :allow-nil t)
        (config-field-spec :environment :list :allow-nil t)
        (config-field-spec :working-directory :path :allow-nil t)
        (config-field-spec :language-id :string :default "plaintext")
        (config-field-spec :workspace-roots :list :allow-nil t)
        (config-field-spec :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t
           :default 30)))

;;; LSP server configuration and Content-Length JSON-RPC client

(defclass lsp-server-config ()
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

(defun %lsp-schema-default (key fallback)
  (multiple-value-bind (value supplied-p)
      (config-default-value (default-config-schema-registry) :lsp-server key)
    (if supplied-p value fallback)))

(defun make-lsp-server-config (&key id command arguments environment working-directory
                                    (language-id (%lsp-schema-default :language-id "plaintext"))
                                    workspace-roots
                                    (timeout (%lsp-schema-default :timeout +integration-default-timeout+)))
  "Create and validate an LSP-SERVER-CONFIG."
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
      (make-instance 'lsp-server-config
                     :id normalized-id
                     :command (namestring command-path)
                     :arguments args
                     :environment env
                     :working-directory directory
                     :language-id language-id
                     :workspace-roots roots
                     :timeout normalized-timeout))))

(defclass lsp-client ()
  ((config :initarg :config :reader %lsp-client-config)
   (process :initform nil :accessor %lsp-client-process)
   (closed-p :initform nil :accessor %lsp-client-closed-p)
   (initialized-p :initform nil :accessor %lsp-client-initialized-p-slot)
   (next-id :initform 0 :accessor %lsp-client-next-id)
   (mutex :initform (make-lock :name "lsp-client") :accessor %lsp-client-mutex)
   (capabilities :initform nil :accessor lsp-client-capabilities)
   (server-info :initform nil :accessor lsp-client-server-info)
   (open-documents :initform (make-hash-table :test #'equal)
                   :reader %lsp-client-open-documents))
  (:documentation "LSP JSON-RPC client over a local Content-Length framed subprocess."))

(defun make-lsp-client (config)
  "Create an LSP-CLIENT for CONFIG."
  (check-type config lsp-server-config)
  (make-instance 'lsp-client
                 :config config))

(defun lsp-client-initialized-p (client)
  "Return true when LSP CLIENT completed initialization."
  (check-type client lsp-client)
  (%lsp-client-initialized-p-slot client))

(defun %lsp-server-id (client)
  (lsp-server-config-id (%lsp-client-config client)))

(defmacro %with-lsp-client-lock ((client) &body body)
  `(with-lock ((%lsp-client-mutex ,client))
     ,@body))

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
  (check-type client lsp-client)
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
  (check-type client lsp-client)
  (when (%lsp-client-process client)
    (when (and (%lsp-client-initialized-p-slot client)
               (integration-process-alive-p (%lsp-client-process client)))
      (ailh-kernel:with-cleanup-errors-ignored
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
     (%data-to-json value))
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
            :data (%json-to-data data-value)
            :reason (format nil "JSON-RPC error ~D: ~A" code-value message-value))))

(defun %lsp-send-cancel (client request-id &optional reason)
  (declare (ignore reason))
  (ailh-kernel:with-cleanup-errors-ignored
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
                  (list (cons "uri" (%pathname-to-file-uri root))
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
  (check-type client lsp-client)
  (call-with-telemetry-span
   "lsp.request" :client
   (lambda ()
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
   :attributes (list :lsp.server.id (%lsp-server-id client)
                     :lsp.method method)))

(defun lsp-client-notify (client method params &key cancellation-token timeout)
  "Send one JSON-RPC notification to CLIENT."
  (check-type client lsp-client)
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
