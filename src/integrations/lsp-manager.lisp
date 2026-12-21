(in-package #:lisp-harness.integrations)

;;; LSP manager and guarded code-navigation tools

(defun %coerce-lsp-config (config)
  (cond
    ((typep config '<lsp-server-config>) config)
    ((%plist-p config)
     (handler-case
         (apply #'make-lsp-server-config config)
       (invalid-integration-config (condition) (error condition))
       (error (condition)
         (error 'invalid-integration-config
                :reason (format nil "Invalid LSP server configuration: ~A" condition)))))
    (t (error 'invalid-integration-config
              :reason "LSP server configuration must be an <LSP-SERVER-CONFIG> or plist."))))

(defclass <lsp-manager> ()
  ((configs :initform (make-hash-table :test #'equal)
            :reader %lsp-manager-configs)
   (server-order :initform '() :accessor %lsp-manager-server-order)
   (clients :initform (make-hash-table :test #'equal)
            :reader %lsp-manager-clients)
   (statuses :initform (make-hash-table :test #'equal)
             :reader %lsp-manager-statuses)
   (last-errors :initform (make-hash-table :test #'equal)
                :reader %lsp-manager-last-errors)
   (registry :initform nil :accessor %lsp-manager-registry)
   (executor :initform nil :accessor %lsp-manager-executor)
   (tool-scope :initform nil :accessor %lsp-manager-tool-scope)
   (tools-installed-p :initform nil :accessor %lsp-manager-tools-installed-p)
   (mutex :initarg :mutex :initform nil :accessor %lsp-manager-mutex))
  (:documentation "Settings-driven manager for local LSP servers and navigation tools."))

#+sb-thread
(defmacro %with-lsp-manager-lock ((manager) &body body)
  `(sb-thread:with-mutex ((%lsp-manager-mutex ,manager)) ,@body))

#-sb-thread
(defmacro %with-lsp-manager-lock ((manager) &body body)
  `(progn ,manager ,@body))

(defun make-lsp-manager (&key servers)
  "Create an <LSP-MANAGER> with optional initial server configurations."
  (let ((manager (make-instance '<lsp-manager>
                                :mutex #+sb-thread
                                (sb-thread:make-mutex :name "lsp-manager"))))
    (dolist (config (or servers '()) manager)
      (lsp-manager-register-server manager config))))

(defun lsp-manager-register-server (manager config)
  "Register an LSP server configuration and return the configuration."
  (check-type manager <lsp-manager>)
  (let ((config (%coerce-lsp-config config)))
    (%with-lsp-manager-lock (manager)
      (let ((id (lsp-server-config-id config)))
        (when (nth-value 1 (gethash id (%lsp-manager-configs manager)))
          (error 'duplicate-lsp-server
                 :server-id id
                 :reason (format nil "LSP server ~S is already registered." id)))
        (setf (gethash id (%lsp-manager-configs manager)) config)
        (setf (%lsp-manager-server-order manager)
              (append (%lsp-manager-server-order manager) (list id)))
        (setf (gethash id (%lsp-manager-statuses manager)) :registered)))
    config))

(defun %lsp-normalize-server-id (server-id)
  (cond
    ((stringp server-id) (copy-seq server-id))
    ((symbolp server-id) (string-downcase (symbol-name server-id)))
    (t server-id)))

(defun %lsp-manager-config (manager server-id)
  (check-type manager <lsp-manager>)
  (let ((id (%lsp-normalize-server-id server-id)))
    (multiple-value-bind (config present-p)
        (gethash id (%lsp-manager-configs manager))
      (unless present-p
        (error 'lsp-unknown-server
               :server-id id
               :reason (format nil "Unknown LSP server ~S." server-id)))
      config)))

(defun lsp-manager-client (manager server-id)
  "Return the active LSP client for SERVER-ID, or NIL."
  (check-type manager <lsp-manager>)
  (gethash (%lsp-normalize-server-id server-id) (%lsp-manager-clients manager)))

(defun %lsp-ensure-client (manager server-id)
  (check-type manager <lsp-manager>)
  (let ((config (%lsp-manager-config manager server-id))
        (id (%lsp-normalize-server-id server-id)))
    (multiple-value-bind (existing present-p)
        (gethash id (%lsp-manager-clients manager))
      (when (and present-p existing (lsp-client-initialized-p existing))
        (return-from %lsp-ensure-client existing))
      (let ((client nil))
        (handler-case
            (progn
              (setf (gethash id (%lsp-manager-statuses manager)) :starting)
              (setf client (make-lsp-client config))
              (lsp-client-connect client)
              (lsp-client-initialize client)
              (setf (gethash id (%lsp-manager-clients manager)) client)
              (remhash id (%lsp-manager-last-errors manager))
              (setf (gethash id (%lsp-manager-statuses manager)) :ready)
              client)
          (error (condition)
            (when client
              (ignore-errors (lsp-client-close client)))
            (remhash id (%lsp-manager-clients manager))
            (setf (gethash id (%lsp-manager-statuses manager)) :error
                  (gethash id (%lsp-manager-last-errors manager))
                  (princ-to-string condition))
            (error condition)))))))

(defun %lsp-manager-read-roots (manager)
  (let ((roots '()))
    (maphash (lambda (id config)
               (declare (ignore id))
               (dolist (root (lsp-server-config-workspace-roots config))
                 (pushnew root roots :test #'equal)))
             (%lsp-manager-configs manager))
    (copy-list roots)))

(defun lsp-navigation-tool-definitions (&key (timeout +integration-default-timeout+))
  "Return the five LSP navigation tool definitions in deterministic order."
  (let* ((server-param (make-tool-parameter
                        :name :server_id
                        :type 'string
                        :description "Registered LSP server id."
                        :required-p t))
         (path-param (make-tool-parameter
                      :name :path
                      :type 'string
                      :description "Absolute path to a file inside the server workspace."
                      :required-p t))
         (line-param (make-tool-parameter
                      :name :line
                      :type 'integer
                      :description "Zero-based line number."
                      :required-p t))
         (character-param (make-tool-parameter
                           :name :character
                           :type 'integer
                           :description "Zero-based UTF-16 character offset."
                           :required-p t)))
    (list
     (make-tool-definition
      :id :lsp_definition
      :description "Find LSP definition locations for a symbol."
      :parameters (list server-param path-param line-param character-param)
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil)
     (make-tool-definition
      :id :lsp_references
      :description "Find LSP references for a symbol."
      :parameters (append (list server-param path-param line-param character-param)
                          (list (make-tool-parameter
                                 :name :include_declaration
                                 :type 'boolean
                                 :description "Whether to include declarations."
                                 :default nil)))
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil)
     (make-tool-definition
      :id :lsp_document_symbols
      :description "List LSP symbols in a document."
      :parameters (list server-param path-param)
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil)
     (make-tool-definition
      :id :lsp_workspace_symbols
      :description "Search LSP workspace symbols by query."
      :parameters (list server-param
                        (make-tool-parameter
                         :name :query
                         :type 'string
                         :description "Workspace symbol query."
                         :required-p t))
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil)
     (make-tool-definition
      :id :lsp_diagnostics
      :description "Fetch LSP pull diagnostics for a document."
      :parameters (list server-param path-param)
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil))))

(defun %lsp-validate-position (line character)
  (unless (and (integerp line) (>= line 0))
    (%data-error "LSP line must be a nonnegative integer, got ~S." line))
  (unless (and (integerp character) (>= character 0))
    (%data-error "LSP character must be a nonnegative integer, got ~S." character)))

(defun %lsp-authorize-path (config execution-context path)
  (let ((canonical (authorize-tool-path execution-context path :read))
        (permission (tool-execution-context-permission execution-context)))
    (unless (some (lambda (root)
                    (%pathname-under-directory-p canonical root))
                  (lsp-server-config-workspace-roots config))
      (error 'tool-permission-denied
             :tool-id (and permission (tool-permission-tool-id permission))
             :operation :filesystem-read
             :target path
             :reason "Path is outside the selected LSP server workspace roots."))
    canonical))

(defun %lsp-handler-timeout (config execution-context)
  (or (tool-execution-context-timeout execution-context)
      (lsp-server-config-timeout config)))

(defun lsp-navigation-tool-handlers (manager &key scope)
  "Return a property list mapping LSP tool ids to guarded handler functions."
  (declare (ignore scope))
  (check-type manager <lsp-manager>)
  (flet ((server-and-config (arguments)
           (let* ((server-id (getf arguments :server_id))
                  (config (%lsp-manager-config manager server-id)))
             (values server-id config))))
    (list
     :lsp_definition
     (lambda (arguments execution-context)
       (multiple-value-bind (server-id config)
           (server-and-config arguments)
         (let ((line (getf arguments :line))
               (character (getf arguments :character)))
           (%lsp-validate-position line character)
           (let* ((canonical (%lsp-authorize-path
                              config execution-context (getf arguments :path)))
                  (client (%lsp-ensure-client manager server-id)))
             (lsp-client-definition
              client canonical line character
              :cancellation-token
              (tool-execution-context-cancellation-token execution-context)
              :timeout (%lsp-handler-timeout config execution-context))))))
     :lsp_references
     (lambda (arguments execution-context)
       (multiple-value-bind (server-id config)
           (server-and-config arguments)
         (let ((line (getf arguments :line))
               (character (getf arguments :character))
               (include (getf arguments :include_declaration)))
           (%lsp-validate-position line character)
           (let* ((canonical (%lsp-authorize-path
                              config execution-context (getf arguments :path)))
                  (client (%lsp-ensure-client manager server-id)))
             (lsp-client-references
              client canonical line character
              :include-declaration (not (null include))
              :cancellation-token
              (tool-execution-context-cancellation-token execution-context)
              :timeout (%lsp-handler-timeout config execution-context))))))
     :lsp_document_symbols
     (lambda (arguments execution-context)
       (multiple-value-bind (server-id config)
           (server-and-config arguments)
         (let* ((canonical (%lsp-authorize-path
                            config execution-context (getf arguments :path)))
                (client (%lsp-ensure-client manager server-id)))
           (lsp-client-document-symbols
            client canonical
            :cancellation-token
            (tool-execution-context-cancellation-token execution-context)
            :timeout (%lsp-handler-timeout config execution-context)))))
     :lsp_workspace_symbols
     (lambda (arguments execution-context)
       (multiple-value-bind (server-id config)
           (server-and-config arguments)
         (let ((query (getf arguments :query)))
           (unless (stringp query)
             (%data-error "LSP workspace symbol query must be a string."))
           (let ((client (%lsp-ensure-client manager server-id)))
             (lsp-client-workspace-symbols
              client query
              :cancellation-token
              (tool-execution-context-cancellation-token execution-context)
              :timeout (%lsp-handler-timeout config execution-context))))))
     :lsp_diagnostics
     (lambda (arguments execution-context)
       (multiple-value-bind (server-id config)
           (server-and-config arguments)
         (let* ((canonical (%lsp-authorize-path
                            config execution-context (getf arguments :path)))
                (client (%lsp-ensure-client manager server-id)))
           (lsp-client-diagnostics
            client canonical
            :cancellation-token
            (tool-execution-context-cancellation-token execution-context)
            :timeout (%lsp-handler-timeout config execution-context))))))))

(defun install-lsp-tools (manager registry executor &key scope)
  "Register LSP navigation tool definitions, handlers, and permissions."
  (check-type manager <lsp-manager>)
  (check-type registry <tool-registry>)
  (check-type executor <tool-executor>)
  (when (and scope (not (typep scope '<scope>)))
    (error 'invalid-integration-config
           :reason "LSP tool :SCOPE must be NIL or a <SCOPE>."))
  (setf (%lsp-manager-registry manager) registry
        (%lsp-manager-executor manager) executor
        (%lsp-manager-tool-scope manager) scope
        (%lsp-manager-tools-installed-p manager) t)
  (let ((definitions (lsp-navigation-tool-definitions))
        (handlers (lsp-navigation-tool-handlers manager))
        (roots (%lsp-manager-read-roots manager)))
    (dolist (definition definitions)
      (let* ((tool-id (tool-definition-id definition))
             (handler (getf handlers tool-id))
             (permission (make-tool-permission :tool-id tool-id
                                               :filesystem-read-roots roots
                                               :risk-level :low
                                               :requires-approval-p nil)))
        (unless handler
          (error 'invalid-integration-config
                 :reason (format nil "Missing LSP handler for ~S." tool-id)))
        (tool-executor-register executor tool-id handler)
        (tool-executor-register-permission executor permission)
        (tool-registry-register registry definition :scope scope))))
  manager)

(defun lsp-manager-start (manager &key registry executor scope)
  "Start configured LSP servers and optionally install navigation tools."
  (check-type manager <lsp-manager>)
  (when (or (and registry (not (typep registry '<tool-registry>)))
            (and executor (not (typep executor '<tool-executor>))))
    (error 'invalid-integration-config
           :reason "LSP manager :REGISTRY and :EXECUTOR must be a <TOOL-REGISTRY> and <TOOL-EXECUTOR>."))
  (when (and (or registry executor) (not (and registry executor)))
    (error 'invalid-integration-config
           :reason "LSP manager requires both :REGISTRY and :EXECUTOR to install tools."))
  (dolist (server-id (copy-list (%lsp-manager-server-order manager)))
    (handler-case
        (%lsp-ensure-client manager server-id)
      (error () nil)))
  (when (and registry executor)
    (unless (%lsp-manager-tools-installed-p manager)
      (install-lsp-tools manager registry executor :scope scope)))
  manager)

(defun lsp-manager-close (manager)
  "Close all active LSP clients managed by MANAGER."
  (check-type manager <lsp-manager>)
  (%with-lsp-manager-lock (manager)
    (maphash (lambda (server-id client)
               (declare (ignore server-id))
               (ignore-errors (lsp-client-close client)))
             (%lsp-manager-clients manager))
    (clrhash (%lsp-manager-clients manager))
    (loop for server-id in (%lsp-manager-server-order manager)
          for status = (gethash server-id (%lsp-manager-statuses manager))
          when (member status '(:ready :starting) :test #'eq)
            do (setf (gethash server-id (%lsp-manager-statuses manager)) :stopped)))
  manager)

(defun lsp-manager-diagnostics (manager)
  "Return deterministic per-server diagnostics plists."
  (check-type manager <lsp-manager>)
  (%with-lsp-manager-lock (manager)
    (loop for server-id in (%lsp-manager-server-order manager)
          for config = (gethash server-id (%lsp-manager-configs manager))
          for client = (gethash server-id (%lsp-manager-clients manager))
          collect
          (list :id server-id
                :command (lsp-server-config-command config)
                :language-id (lsp-server-config-language-id config)
                :workspace-roots (mapcar #'namestring
                                         (lsp-server-config-workspace-roots config))
                :status (gethash server-id (%lsp-manager-statuses manager) :registered)
                :ready-p (and client (lsp-client-initialized-p client))
                :initialized-p (and client (lsp-client-initialized-p client))
                :capabilities (and client (lsp-client-capabilities client))
                :server-info (and client (lsp-client-server-info client))
                :last-error (gethash server-id (%lsp-manager-last-errors manager))))))
