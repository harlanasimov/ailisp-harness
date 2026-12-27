(in-package #:ailh-integrations)

;;; LSP manager and guarded code-navigation tools

(defun %coerce-lsp-config (config)
  (cond
    ((typep config 'lsp-server-config) config)
    ((%plist-p config)
     (handler-case
         (apply #'make-lsp-server-config config)
       (invalid-integration-config (condition) (error condition))
       (error (condition)
         (error 'invalid-integration-config
                :reason (format nil "Invalid LSP server configuration: ~A" condition)))))
    (t (error 'invalid-integration-config
              :reason "LSP server configuration must be an LSP-SERVER-CONFIG or plist."))))

(defclass lsp-manager ()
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
   (tools-fiber-owned-p :initform nil :accessor %lsp-manager-tools-fiber-owned-p)
   (tool-effects :initform '() :accessor %lsp-manager-tool-effects)
   (mutex :initform (make-lock :name "lsp-manager") :accessor %lsp-manager-mutex))
  (:documentation "Settings-driven manager for local LSP servers and navigation tools."))

(defmacro %with-lsp-manager-lock ((manager) &body body)
  `(with-lock ((%lsp-manager-mutex ,manager))
     ,@body))

(defun make-lsp-manager (&key servers)
  "Create an LSP-MANAGER with optional initial server configurations."
  (let ((manager (make-instance 'lsp-manager)))
    (dolist (config (or servers '()) manager)
      (lsp-manager-register-server manager config))))

(defun lsp-manager-register-server (manager config)
  "Register an LSP server configuration and return the configuration."
  (check-type manager lsp-manager)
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
  (check-type manager lsp-manager)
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
  (check-type manager lsp-manager)
  (gethash (%lsp-normalize-server-id server-id) (%lsp-manager-clients manager)))

(defun %lsp-ensure-client (manager server-id)
  (check-type manager lsp-manager)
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
              (ailh-kernel:with-cleanup-errors-ignored
       (lsp-client-close client)))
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

(defun %lsp-authorize-write-path (config execution-context path)
  (let ((canonical (authorize-tool-path execution-context path :write))
        (permission (tool-execution-context-permission execution-context)))
    (unless (some (lambda (root)
                    (%pathname-under-directory-p canonical root))
                  (lsp-server-config-workspace-roots config))
      (error 'tool-permission-denied
             :tool-id (and permission (tool-permission-tool-id permission))
             :operation :filesystem-write
             :target path
             :reason "Path is outside the selected LSP server workspace roots."))
    canonical))

(defun %lsp-apply-workspace-edit (client config execution-context edit
                                          &key (sync-documents-p t))
  "Authorize and apply parsed LSP workspace EDIT, returning a result plist."
  (check-type client lsp-client)
  (when (getf edit :file-operations)
    (error 'lsp-edit-error
           :server-id (lsp-server-config-id config)
           :reason "LSP workspace edit file create/rename/delete operations are not supported."))
  (let ((plans '())
        (files '())
        (edit-count 0))
    (dolist (group (getf edit :text-edits))
      (let* ((path (getf group :path))
             (canonical (%lsp-authorize-write-path config execution-context path))
             (version (getf group :version))
             (current-version (%lsp-client-document-version client canonical))
             (plan (assoc canonical plans :test #'equal)))
        (when (and version current-version (/= version current-version))
          (error 'lsp-edit-error
                 :server-id (lsp-server-config-id config)
                 :reason (format nil "LSP edit document version ~D does not match open version ~D for ~A."
                                 version current-version canonical)))
        (incf edit-count (length (getf group :edits)))
        (unless (member canonical files :test #'equal)
          (push canonical files))
        (let* ((base-text (if plan
                              (cdr plan)
                              (read-tool-file execution-context canonical)))
               (new-text (%lsp-apply-text-edits
                          base-text (getf group :edits)
                          (format nil "LSP edit for ~A" canonical))))
          (if plan
              (setf (cdr plan) new-text)
              (push (cons canonical new-text) plans)))))
    (setf plans (nreverse plans)
          files (nreverse files))
    (dolist (plan plans)
      (write-tool-file execution-context (car plan) (cdr plan) :if-exists :supersede))
    (when sync-documents-p
      (dolist (plan plans)
        (when (%lsp-client-document-version client (car plan))
          (lsp-client-sync-document
           client (car plan) (cdr plan)
           :timeout (lsp-server-config-timeout config)))))
    (list :changed-p (not (null plans))
          :edit-count edit-count
          :files (mapcar #'namestring files))))

(defun %lsp-server-apply-edit-handler (client config execution-context)
  (lambda (edit-value)
    (handler-case
        (let ((edit (%lsp-parse-workspace-edit edit-value "LSP workspace/applyEdit")))
          (if edit
              (progn
                (%lsp-apply-workspace-edit client config execution-context edit
                                           :sync-documents-p nil)
                (list :applied t))
              (list :applied t)))
      (error (condition)
        (list :applied nil
              :failure-reason (let ((text (princ-to-string condition)))
                                (subseq text 0 (min 512 (length text)))))))))

(defun %lsp-apply-result-json (result &key applied fallback-reason)
  (make-json-object
   (append
    (list (cons "applied" (if applied :true :false))
          (cons "changed" (if (getf result :changed-p) :true :false))
          (cons "editCount" (or (getf result :edit-count) 0))
          (cons "files"
                (make-json-array
                 (mapcar (lambda (file) file) (getf result :files)))))
    (when fallback-reason
      (list (cons "reason" fallback-reason))))))

(defun lsp-edit-tool-definitions (&key (timeout +integration-default-timeout+))
  "Return LSP edit/document synchronization tool definitions."
  (let ((server-param (make-tool-parameter :name :server_id :type 'string
                                           :description "Registered LSP server id."
                                           :required-p t))
        (path-param (make-tool-parameter :name :path :type 'string
                                         :description "Absolute path to a file inside the server workspace."
                                         :required-p t)))
    (flet ((definition (id description parameters &key side-effect-p)
             (make-tool-definition
              :id id
              :description description
              :parameters parameters
              :output-type 'string
              :timeout timeout
              :host-mode :remote
              :concurrency-safety :exclusive
              :side-effect-p side-effect-p))
           (pos-param (name description)
             (make-tool-parameter :name name :type 'integer
                                  :description description :required-p t)))
      (list
       (definition :lsp_open_document
                   "Open/synchronize a document on the LSP server."
                   (list server-param path-param))
       (definition :lsp_change_document
                   "Send a full-text document change to the LSP server (TEXT defaults to disk content)."
                   (list server-param path-param
                         (make-tool-parameter :name :text
                                              :type '(or null string)
                                              :description "Optional full document text."
                                              :default nil)))
       (definition :lsp_close_document
                   "Close a synchronized document on the LSP server."
                   (list server-param path-param))
       (definition :lsp_format
                   "Preview LSP formatting edits for a document without writing files."
                   (list server-param path-param
                         (make-tool-parameter :name :tab_size :type 'integer
                                              :description "Tab size." :default 2)
                         (make-tool-parameter :name :insert_spaces :type 'boolean
                                              :description "Use spaces instead of tabs."
                                              :default t)))
       (definition :lsp_apply_format
                   "Compute and apply LSP formatting edits to the document on disk."
                   (list server-param path-param
                         (make-tool-parameter :name :tab_size :type 'integer
                                              :description "Tab size." :default 2)
                         (make-tool-parameter :name :insert_spaces :type 'boolean
                                              :description "Use spaces instead of tabs."
                                              :default t))
                   :side-effect-p t)
       (definition :lsp_rename
                   "Preview an LSP symbol rename WorkspaceEdit without writing files."
                   (list server-param path-param
                         (pos-param :line "Zero-based line number.")
                         (pos-param :character "Zero-based UTF-16 character offset.")
                         (make-tool-parameter :name :new_name :type 'string
                                              :description "New symbol name."
                                              :required-p t)))
       (definition :lsp_apply_rename
                   "Compute and apply an LSP symbol rename WorkspaceEdit."
                   (list server-param path-param
                         (pos-param :line "Zero-based line number.")
                         (pos-param :character "Zero-based UTF-16 character offset.")
                         (make-tool-parameter :name :new_name :type 'string
                                              :description "New symbol name."
                                              :required-p t))
                   :side-effect-p t)
       (definition :lsp_code_actions
                   "List LSP code actions for a document range without applying them."
                   (list server-param path-param
                         (pos-param :start_line "Range start line.")
                         (pos-param :start_character "Range start UTF-16 offset.")
                         (pos-param :end_line "Range end line.")
                         (pos-param :end_character "Range end UTF-16 offset.")
                         (make-tool-parameter :name :only
                                              :type '(or null string)
                                              :description "Optional code action kind filter."
                                              :default nil)))
       (definition :lsp_apply_code_action
                   "Apply the LSP code action at INDEX (edit or server command)."
                   (list server-param path-param
                         (pos-param :start_line "Range start line.")
                         (pos-param :start_character "Range start UTF-16 offset.")
                         (pos-param :end_line "Range end line.")
                         (pos-param :end_character "Range end UTF-16 offset.")
                         (make-tool-parameter :name :index :type 'integer
                                              :description "Zero-based code action index."
                                              :default 0)
                         (make-tool-parameter :name :only
                                              :type '(or null string)
                                              :description "Optional code action kind filter."
                                              :default nil))
                   :side-effect-p t)))))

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
  (check-type manager lsp-manager)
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

(defun lsp-edit-tool-handlers (manager &key scope)
  "Return a property list mapping LSP edit tools to guarded handlers."
  (declare (ignore scope))
  (check-type manager lsp-manager)
  (flet ((server-and-config (arguments)
           (let* ((server-id (getf arguments :server_id))
                  (config (%lsp-manager-config manager server-id)))
             (values server-id config))))
    (labels ((with-synced (arguments execution-context body)
               (multiple-value-bind (server-id config)
                   (server-and-config arguments)
                 (let* ((canonical (%lsp-authorize-path config execution-context
                                                         (getf arguments :path)))
                        (text (read-tool-file execution-context canonical))
                        (client (%lsp-ensure-client manager server-id))
                        (token (tool-execution-context-cancellation-token execution-context))
                        (timeout (%lsp-handler-timeout config execution-context))
                        (document (lsp-client-sync-document
                                   client canonical text
                                   :cancellation-token token
                                   :timeout timeout)))
                   (funcall body client config canonical text token timeout document)))))
      (list
       :lsp_open_document
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore client config canonical text token timeout))
             (%encode-json (%data-to-json document)))))
       :lsp_change_document
       (lambda (arguments execution-context)
         (let* ((server-id (getf arguments :server_id))
                (config (%lsp-manager-config manager server-id))
                (canonical (%lsp-authorize-path config execution-context (getf arguments :path)))
                (requested (getf arguments :text))
                (text (if (stringp requested)
                          (%lsp-check-text-bytes requested "LSP document text")
                          (read-tool-file execution-context canonical)))
                (client (%lsp-ensure-client manager server-id))
                (token (tool-execution-context-cancellation-token execution-context))
                (timeout (%lsp-handler-timeout config execution-context))
                (document (lsp-client-sync-document client canonical text
                                                    :cancellation-token token
                                                    :timeout timeout)))
           (%encode-json (%data-to-json document))))
       :lsp_close_document
       (lambda (arguments execution-context)
         (multiple-value-bind (server-id config) (server-and-config arguments)
           (declare (ignore server-id))
           (let* ((canonical (%lsp-authorize-path config execution-context (getf arguments :path)))
                  (client (%lsp-ensure-client manager (getf arguments :server_id)))
                  (token (tool-execution-context-cancellation-token execution-context))
                  (timeout (%lsp-handler-timeout config execution-context))
                  (result (lsp-client-did-close client canonical
                                                :cancellation-token token
                                                :timeout timeout)))
             (%encode-json (%data-to-json result)))))
       :lsp_format
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore config text document))
             (lsp-client-format-document
              client canonical
              :tab-size (getf arguments :tab_size)
              :insert-spaces (not (null (getf arguments :insert_spaces)))
              :cancellation-token token
              :timeout timeout))))
       :lsp_apply_format
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore text document))
             (let* ((edits (lsp-client-format-edits
                            client canonical
                            (getf arguments :tab_size)
                            (not (null (getf arguments :insert_spaces)))
                            :cancellation-token token
                            :timeout timeout))
                    (edit (list :text-edits
                                (if edits
                                    (list (list :uri (%pathname-to-file-uri canonical)
                                                :path canonical
                                                :version nil
                                                :edits edits))
                                    '())
                                :file-operations '()))
                    (result (if edits
                                (%lsp-apply-workspace-edit client config execution-context edit)
                                (list :changed-p nil :edit-count 0 :files '()))))
               (%encode-json (%lsp-apply-result-json result :applied t))))))
       :lsp_rename
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore config text document))
             (lsp-client-rename client canonical
                                (getf arguments :line) (getf arguments :character)
                                (getf arguments :new_name)
                                :cancellation-token token
                                :timeout timeout))))
       :lsp_apply_rename
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore text document))
             (let ((edit (lsp-client-rename-edit
                          client canonical
                          (getf arguments :line) (getf arguments :character)
                          (getf arguments :new_name)
                          :cancellation-token token
                          :timeout timeout)))
               (if (null edit)
                   (%encode-json (%lsp-apply-result-json
                                  (list :changed-p nil :edit-count 0 :files '())
                                  :applied nil :fallback-reason "LSP rename returned no edit."))
                   (let ((result (%lsp-apply-workspace-edit
                                  client config execution-context edit)))
                     (%encode-json (%lsp-apply-result-json result :applied t))))))))
       :lsp_code_actions
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore config text document))
             (lsp-client-code-actions
              client canonical
              (getf arguments :start_line)
              (getf arguments :start_character)
              (getf arguments :end_line)
              (getf arguments :end_character)
              :only (getf arguments :only)
              :cancellation-token token
              :timeout timeout))))
       :lsp_apply_code_action
       (lambda (arguments execution-context)
         (with-synced arguments execution-context
           (lambda (client config canonical text token timeout document)
             (declare (ignore text document))
             (let* ((actions (lsp-client-code-actions-data
                              client canonical
                              (getf arguments :start_line)
                              (getf arguments :start_character)
                              (getf arguments :end_line)
                              (getf arguments :end_character)
                              :only (getf arguments :only)
                              :cancellation-token token
                              :timeout timeout))
                    (index (getf arguments :index))
                    (action (and (integerp index) (>= index 0) (nth index actions))))
               (unless action
                 (error 'lsp-edit-error
                        :server-id (lsp-server-config-id config)
                        :reason (format nil "LSP code action index ~S is out of range." index)))
               (when (getf action :disabled-p)
                 (error 'lsp-edit-error
                        :server-id (lsp-server-config-id config)
                        :reason "Selected LSP code action is disabled."))
               (cond
                 ((getf action :edit)
                  (let ((result (%lsp-apply-workspace-edit
                                 client config execution-context (getf action :edit))))
                    (%encode-json
                     (make-json-object
                      (list (cons "applied" :true)
                            (cons "mode" "edit")
                            (cons "actionIndex" index)
                            (cons "title" (getf action :title))
                            (cons "changed" (if (getf result :changed-p) :true :false))
                            (cons "editCount" (getf result :edit-count))
                            (cons "files"
                                  (make-json-array
                                   (mapcar (lambda (file) file) (getf result :files)))))))))
                 ((getf action :command)
                  (let* ((command-object (getf action :command))
                         (command-name (json-object-get command-object "command"))
                         (arguments-json (json-object-get command-object "arguments"
                                                          (make-json-array nil)))
                         (command-result
                           (lsp-client-execute-command
                            client command-name arguments-json
                            :cancellation-token token
                            :timeout timeout
                            :apply-edit-handler
                            (%lsp-server-apply-edit-handler
                             client config execution-context))))
                    (%encode-json
                     (make-json-object
                      (list (cons "applied" :true)
                            (cons "mode" "command")
                            (cons "actionIndex" index)
                            (cons "title" (getf action :title))
                            (cons "command" command-name)
                            (cons "result" (%decode-json command-result)))))))
                 (t
                  (error 'lsp-edit-error
                         :server-id (lsp-server-config-id config)
                         :reason "Selected LSP code action has neither an edit nor a command.")))))))))))

(defun lsp-tool-definitions (&key (timeout +integration-default-timeout+))
  "Return all LSP tool definitions (navigation plus edit tools)."
  (append (lsp-navigation-tool-definitions :timeout timeout)
          (lsp-edit-tool-definitions :timeout timeout)))

(defun lsp-tool-handlers (manager &key scope)
  "Return all LSP tool handlers (navigation plus edit handlers)."
  (append (lsp-navigation-tool-handlers manager :scope scope)
          (lsp-edit-tool-handlers manager :scope scope)))

(defun install-lsp-tools (manager registry executor &key scope)
  "Register LSP navigation tool definitions, handlers, and permissions."
  (check-type manager lsp-manager)
  (check-type registry tool-registry)
  (check-type executor tool-executor)
  (when (and scope (not (typep scope 'scope)))
    (error 'invalid-integration-config
           :reason "LSP tool :SCOPE must be NIL or a SCOPE."))
  (setf (%lsp-manager-registry manager) registry
        (%lsp-manager-executor manager) executor
        (%lsp-manager-tool-scope manager) scope
        (%lsp-manager-tools-installed-p manager) t
        (%lsp-manager-tools-fiber-owned-p manager)
        (not (null (ailh-kernel:current-resource-owner))))
  (let ((definitions (lsp-tool-definitions))
        (handlers (lsp-tool-handlers manager))
        (roots (%lsp-manager-read-roots manager))
        (effects '()))
    (setf (%lsp-manager-tool-effects manager) '())
    (dolist (definition definitions)
      (let* ((tool-id (tool-definition-id definition))
             (handler (getf handlers tool-id))
             (write-tool-p (member tool-id
                                   '(:lsp_apply_format :lsp_apply_rename
                                     :lsp_apply_code_action)
                                   :test #'eq))
             (permission (make-tool-permission
                          :tool-id tool-id
                          :filesystem-read-roots roots
                          :filesystem-write-roots (when write-tool-p roots)
                          :risk-level (if write-tool-p :medium :low)
                          :requires-approval-p (not (null write-tool-p)))))
        (unless handler
          (error 'invalid-integration-config
                 :reason (format nil "Missing LSP handler for ~S." tool-id)))
        (let ((registration (tool-registry-register registry definition
                                                    :scope scope)))
          (handler-case
              (progn
                (tool-executor-register executor tool-id handler)
                (tool-executor-register-permission executor permission))
            (error (condition)
              (when (and scope registration)
                (ailh-kernel:with-cleanup-errors-ignored
                 (scope-resource-dispose registration)))
              (error condition)))
          (when (and scope registration)
            (setf effects (append effects (list registration)))))))
    (setf (%lsp-manager-tool-effects manager) effects))
  manager)

(defun lsp-manager-start (manager &key registry executor scope)
  "Start configured LSP servers and optionally install navigation tools."
  (check-type manager lsp-manager)
  (when (or (and registry (not (typep registry 'tool-registry)))
            (and executor (not (typep executor 'tool-executor))))
    (error 'invalid-integration-config
           :reason "LSP manager :REGISTRY and :EXECUTOR must be a TOOL-REGISTRY and TOOL-EXECUTOR."))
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

(defun %lsp-cleanup-installed-tools (manager &key force-cleanup-p)
  (let ((registry (%lsp-manager-registry manager))
        (executor (%lsp-manager-executor manager)))
    (when (%lsp-manager-tools-installed-p manager)
      (when (or force-cleanup-p
                (not (%lsp-manager-tools-fiber-owned-p manager)))
        (dolist (definition (lsp-tool-definitions))
          (let ((tool-id (tool-definition-id definition)))
            (when registry
              (ailh-kernel:with-cleanup-errors-ignored
               (tool-registry-remove registry tool-id)))
            (when executor
              (ailh-kernel:with-cleanup-errors-ignored
               (tool-executor-unregister executor tool-id))
              (ailh-kernel:with-cleanup-errors-ignored
               (tool-executor-remove-permission executor tool-id)))))
        (dolist (effect (%lsp-manager-tool-effects manager))
          (ailh-kernel:with-cleanup-errors-ignored
           (scope-resource-dispose effect))))
      (setf (%lsp-manager-tool-effects manager) '()
            (%lsp-manager-tools-installed-p manager) nil
            (%lsp-manager-tools-fiber-owned-p manager) nil))
    manager))

(defun lsp-manager-close (manager &key (force-cleanup-p nil))
  "Close all active LSP clients managed by MANAGER and remove installed tools.

Installations owned by an active resource owner are left for scope disposal
unless FORCE-CLEANUP-P is true (used by explicit runtime reloads)."
  (check-type manager lsp-manager)
  (%with-lsp-manager-lock (manager)
    (maphash (lambda (server-id client)
               (declare (ignore server-id))
               (ailh-kernel:with-cleanup-errors-ignored
       (lsp-client-close client)))
             (%lsp-manager-clients manager))
    (clrhash (%lsp-manager-clients manager))
    (loop for server-id in (%lsp-manager-server-order manager)
          for status = (gethash server-id (%lsp-manager-statuses manager))
          when (member status '(:ready :starting) :test #'eq)
            do (setf (gethash server-id (%lsp-manager-statuses manager)) :stopped))
    (%lsp-cleanup-installed-tools manager :force-cleanup-p force-cleanup-p))
  manager)

(defun lsp-manager-diagnostics (manager)
  "Return deterministic per-server diagnostics plists."
  (check-type manager lsp-manager)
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
                :open-documents (and client (lsp-client-open-documents client))
                :last-error (gethash server-id (%lsp-manager-last-errors manager))))))


(defun %lsp-config-signature (config)
  (list (lsp-server-config-id config)
        (lsp-server-config-command config)
        (copy-list (lsp-server-config-arguments config))
        (copy-tree (lsp-server-config-environment config))
        (lsp-server-config-working-directory config)
        (lsp-server-config-language-id config)
        (mapcar #'namestring (lsp-server-config-workspace-roots config))
        (lsp-server-config-timeout config)))

(defun lsp-manager-matches-configs-p (manager configs)
  "Return true when MANAGER's registered servers match CONFIGS."
  (check-type manager lsp-manager)
  (unless (listp configs)
    (return-from lsp-manager-matches-configs-p nil))
  (let* ((normalized (mapcar #'%coerce-lsp-config configs))
         (ids (mapcar #'lsp-server-config-id normalized)))
    (and (= (length ids) (length (%lsp-manager-server-order manager)))
         (equal ids (%lsp-manager-server-order manager))
         (every (lambda (config)
                  (let ((registered (gethash (lsp-server-config-id config)
                                             (%lsp-manager-configs manager))))
                    (and registered
                         (equal (%lsp-config-signature registered)
                                (%lsp-config-signature config)))))
                normalized))))
