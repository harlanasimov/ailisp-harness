(in-package #:ailh-integrations)

(register-default-config-domain :mcp-server
  :description "Declarative MCP server stdio/HTTP configuration."
  :fields
  (list
        (config-field-spec :id :any :required-p t)
        (config-field-spec :transport :enum :choices '(:stdio :http) :normalizer :keyword
           :default :stdio)
        (config-field-spec :command :path :allow-nil t)
        (config-field-spec :arguments :string-list :allow-nil t)
        (config-field-spec :environment :list :allow-nil t)
        (config-field-spec :working-directory :path :allow-nil t)
        (config-field-spec :url :string :normalizer :http-url :allow-nil t)
        (config-field-spec :headers :list :allow-nil t)
        (config-field-spec :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t
           :default 30)
        (config-field-spec :allow-tools :string-list :allow-nil t)
        (config-field-spec :deny-tools :string-list :allow-nil t)
        (config-field-spec :tool-loading-policy :enum :choices '(:eager :lazy) :normalizer :keyword
           :allow-nil t :default :eager)
        (config-field-spec :auto-approve-read-only-p :boolean :allow-nil t :default t)
        (config-field-spec :require-approval-for-writes-p :boolean :allow-nil t :default t)
        (config-field-spec :authorization :plist :child-domain :mcp-authorization :allow-nil t)
        (config-field-spec :roots :list :allow-nil t)
        (config-field-spec :sampling-policy :enum :choices '(:disabled :allow) :normalizer :keyword
           :allow-nil t :default :disabled)
        (config-field-spec :sampling-max-tokens :integer :minimum 1 :maximum 32768
           :default 1024)
        (config-field-spec :elicitation-policy :enum :choices '(:disabled :ask) :normalizer :keyword
           :allow-nil t :default :disabled)))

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
                        (%file-uri-to-pathname root)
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
    (list :uri (%pathname-to-file-uri directory)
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

(defclass mcp-server-config ()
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

(defun %mcp-schema-default (key fallback)
  (multiple-value-bind (value supplied-p)
      (config-default-value (default-config-schema-registry) :mcp-server key)
    (if supplied-p value fallback)))

(defun make-mcp-server-config
    (&key id
          (transport (%mcp-schema-default :transport :stdio))
          command arguments environment
          working-directory url headers
          (timeout (%mcp-schema-default :timeout +integration-default-timeout+))
          allow-tools deny-tools
          (tool-loading-policy (%mcp-schema-default :tool-loading-policy :eager))
          (auto-approve-read-only-p (%mcp-schema-default :auto-approve-read-only-p t))
          (require-approval-for-writes-p
            (%mcp-schema-default :require-approval-for-writes-p t))
          authorization roots
          (sampling-policy (%mcp-schema-default :sampling-policy :disabled))
          (sampling-max-tokens (%mcp-schema-default :sampling-max-tokens 1024))
          (elicitation-policy (%mcp-schema-default :elicitation-policy :disabled)))
  "Create and validate an MCP-SERVER-CONFIG."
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
         (make-instance 'mcp-server-config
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
         (make-instance 'mcp-server-config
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

(defclass mcp-remote-tool ()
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
    (make-instance 'mcp-remote-tool
                   :name name
                   :description description
                   :input-schema schema
                   :annotations annotations
                   :server-id server-id
                   :read-only-p (%annotations-boolean annotations "readOnlyHint")
                   :destructive-p (%annotations-boolean annotations "destructiveHint"))))
