(in-package #:lisp-harness.integrations)

;;; MCP tool projection, filtering, and manager

(defun %mcp-safe-token (text)
  (let ((result
          (with-output-to-string (out)
            (loop for char across (string-upcase text)
                  do (write-char
                      (if (or (alphanumericp char)
                              (member char '(#\- #\_) :test #'char=))
                          char
                          #\_) out)))))
    (if (zerop (length result)) "TOOL" result)))

(defun mcp-tool-id (server-id tool-name)
  "Build the keyword tool id for SERVER-ID and remote TOOL-NAME."
  (let* ((server (%normalize-integration-id server-id "MCP server"))
         (name (if (symbolp tool-name) (symbol-name tool-name) tool-name)))
    (unless (and (stringp name) (plusp (length name)))
      (error 'invalid-integration-config
             :reason "MCP tool name must be a non-empty string or symbol."))
    (intern (format nil "MCP__~A__~A"
                    (%mcp-safe-token server)
                    (%mcp-safe-token name))
            :keyword)))

(defun %mcp-parameters-from-schema (schema)
  (multiple-value-bind (entries required)
      (%schema-properties schema)
    (loop for (name . subschema) in entries
          for keyword = (%schema-property-keyword name)
          for cl-type = (%schema-cl-type subschema)
          for required-p = (member name required :test #'string=)
          for default-present = (%schema-default-present-p subschema)
          for default-value = (and default-present
                                   (%json->cl-default
                                    (json-object-get subschema "default")))
          collect
          (progn
            (when (and default-present
                       (not (typep default-value cl-type)))
              (%data-error "MCP tool schema default ~S for property ~S does not satisfy type ~S."
                           default-value name cl-type))
            (apply #'make-tool-parameter
                   (append
                    (list :name keyword
                          :type cl-type
                          :description (%schema-property-description subschema)
                          :required-p (not (null required-p)))
                    (when default-present
                      (list :default default-value))))))))

(defun mcp-tool-definition (remote-tool &key (timeout +integration-default-timeout+))
  "Create a normal <TOOL-DEFINITION> for discovered MCP REMOTE-TOOL."
  (check-type remote-tool <mcp-remote-tool>)
  (let* ((server-id (mcp-remote-tool-server-id remote-tool))
         (read-only (mcp-remote-tool-read-only-p remote-tool))
         (parameters (%mcp-parameters-from-schema
                      (mcp-remote-tool-input-schema remote-tool))))
    (make-tool-definition
     :id (mcp-tool-id server-id (mcp-remote-tool-name remote-tool))
     :description (mcp-remote-tool-description remote-tool)
     :parameters parameters
     :output-type 'string
     :timeout timeout
     :host-mode :remote
     :concurrency-safety :exclusive
     :side-effect-p (not read-only))))

(defun mcp-tool-permission (config remote-tool &optional (tool-id nil))
  "Create the <TOOL-PERMISSION> declaration for an MCP REMOTE-TOOL."
  (check-type config <mcp-server-config>)
  (check-type remote-tool <mcp-remote-tool>)
  (let* ((id (or tool-id (mcp-tool-id (mcp-remote-tool-server-id remote-tool)
                                      (mcp-remote-tool-name remote-tool))))
         (read-only (mcp-remote-tool-read-only-p remote-tool))
         (destructive (mcp-remote-tool-destructive-p remote-tool))
         (risk (cond
                 (read-only :low)
                 (destructive :high)
                 (t :medium)))
         (requires-approval
           (if read-only
               (not (mcp-server-config-auto-approve-read-only-p config))
               (mcp-server-config-require-approval-for-writes-p config))))
    (make-tool-permission
     :tool-id id
     :risk-level risk
     :requires-approval-p requires-approval)))

(defun %mcp-pattern-matches-p (pattern name)
  (cond
    ((string= pattern "*") t)
    ((and (> (length pattern) 0)
          (char= (char pattern (1- (length pattern))) #\*))
     (let ((prefix (subseq pattern 0 (1- (length pattern)))))
       (and (>= (length name) (length prefix))
            (string= prefix name :end2 (length prefix)))))
    (t (string= pattern name))))

(defun %mcp-tool-allowed-p (config name)
  (let ((deny (mcp-server-config-deny-tools config))
        (allow (mcp-server-config-allow-tools config)))
    (cond
      ((some (lambda (pattern) (%mcp-pattern-matches-p pattern name)) deny) nil)
      ((null allow) t)
      (t (some (lambda (pattern) (%mcp-pattern-matches-p pattern name)) allow)))))

(defun %mcp-instructions-section-name (server-id)
  (let ((server (%normalize-integration-id server-id "MCP server")))
    (intern (format nil "MCP-INSTRUCTIONS-~A" (%mcp-safe-token server))
            :keyword)))

(defun mcp-instructions-section (server-id instructions)
  "Create a <PROMPT-SECTION> carrying MCP server instructions."
  (check-type server-id string)
  (unless (stringp instructions)
    (error 'invalid-integration-config
           :reason "MCP server instructions must be a string."))
  (make-prompt-section
   :name (%mcp-instructions-section-name server-id)
   :content instructions
   :cacheable-p t
   :metadata (list :mcp-server server-id
                   :source :mcp-server-instructions)))

(defclass <mcp-manager> ()
  ((configs :initform (make-hash-table :test #'equal)
            :reader %mcp-manager-configs)
   (server-order :initform '() :accessor %mcp-manager-server-order)
   (clients :initform (make-hash-table :test #'equal)
            :reader %mcp-manager-clients)
   (tools :initform (make-hash-table :test #'eq)
          :reader %mcp-manager-tools-table)
   (tool-order :initform '() :accessor %mcp-manager-tool-order)
   (server-tools :initform (make-hash-table :test #'equal)
                 :reader %mcp-manager-server-tools)
   (discovered :initform (make-hash-table :test #'equal)
               :reader %mcp-manager-discovered)
   (filtered :initform (make-hash-table :test #'equal)
             :reader %mcp-manager-filtered)
   (statuses :initform (make-hash-table :test #'equal)
             :reader %mcp-manager-statuses)
   (last-errors :initform (make-hash-table :test #'equal)
                :reader %mcp-manager-last-errors)
   (http-transport :initarg :http-transport
                   :initform nil
                   :reader %mcp-manager-http-transport)
   (prompt-registry :initarg :prompt-registry
                    :initform nil
                    :reader %mcp-manager-prompt-registry)
   (prompt-scope :initarg :prompt-scope
                 :initform nil
                 :reader %mcp-manager-prompt-scope)
   (registry :initform nil :accessor %mcp-manager-registry)
   (executor :initform nil :accessor %mcp-manager-executor)
   (tool-scope :initform nil :accessor %mcp-manager-tool-scope)
   (mutex :initarg :mutex :initform nil :accessor %mcp-manager-mutex))
  (:documentation "Settings-driven MCP server manager, tool filter, and guarded tool installer."))

#+sb-thread
(defmacro %with-mcp-manager-lock ((manager) &body body)
  `(sb-thread:with-mutex ((%mcp-manager-mutex ,manager)) ,@body))

#-sb-thread
(defmacro %with-mcp-manager-lock ((manager) &body body)
  `(progn ,manager ,@body))

(defun %coerce-mcp-config (config)
  (cond
    ((typep config '<mcp-server-config>) config)
    ((%plist-p config)
     (handler-case
         (apply #'make-mcp-server-config config)
       (invalid-integration-config (condition) (error condition))
       (error (condition)
         (error 'invalid-integration-config
                :reason (format nil "Invalid MCP server configuration: ~A" condition)))))
    (t (error 'invalid-integration-config
              :reason "MCP server configuration must be an <MCP-SERVER-CONFIG> or plist."))))

(defun make-mcp-manager (&key servers http-transport prompt-registry prompt-scope)
  "Create an <MCP-MANAGER> with optional initial server configurations."
  (when (and http-transport (not (typep http-transport '<http-transport>)))
    (error 'invalid-integration-config
           :reason "MCP manager :HTTP-TRANSPORT must be NIL or an <HTTP-TRANSPORT>."))
  (when (and prompt-registry (not (typep prompt-registry '<prompt-section-registry>)))
    (error 'invalid-integration-config
           :reason "MCP manager :PROMPT-REGISTRY must be NIL or a <PROMPT-SECTION-REGISTRY>."))
  (let ((manager (make-instance '<mcp-manager>
                                :http-transport http-transport
                                :prompt-registry prompt-registry
                                :prompt-scope prompt-scope
                                :mutex #+sb-thread
                                (sb-thread:make-mutex :name "mcp-manager"))))
    (dolist (config (or servers '()) manager)
      (mcp-manager-register-server manager config))))

(defun mcp-manager-register-server (manager config)
  "Register an MCP server configuration and return the configuration."
  (check-type manager <mcp-manager>)
  (let ((config (%coerce-mcp-config config)))
    (%with-mcp-manager-lock (manager)
      (let ((id (mcp-server-config-id config)))
        (when (nth-value 1 (gethash id (%mcp-manager-configs manager)))
          (error 'duplicate-mcp-server
                 :server-id id
                 :reason (format nil "MCP server ~S is already registered." id)))
        (setf (gethash id (%mcp-manager-configs manager)) config)
        (setf (%mcp-manager-server-order manager)
              (append (%mcp-manager-server-order manager) (list id)))
        (setf (gethash id (%mcp-manager-statuses manager)) :registered)))
    config))

(defun mcp-manager-config (manager server-id)
  "Return the registered MCP config for SERVER-ID, or signal MCP-UNKNOWN-SERVER."
  (check-type manager <mcp-manager>)
  (let ((id (cond ((stringp server-id) server-id)
                  ((symbolp server-id) (string-downcase (symbol-name server-id)))
                  (t server-id))))
    (multiple-value-bind (config present-p)
        (gethash id (%mcp-manager-configs manager))
      (unless present-p
        (error 'mcp-unknown-server
               :server-id id
               :reason (format nil "Unknown MCP server ~S." server-id)))
      config)))

(defun mcp-manager-client (manager server-id)
  "Return the active MCP client for SERVER-ID, or NIL."
  (check-type manager <mcp-manager>)
  (let ((id (cond ((stringp server-id) server-id)
                  ((symbolp server-id) (string-downcase (symbol-name server-id)))
                  (t server-id))))
    (gethash id (%mcp-manager-clients manager))))

(defun mcp-manager-ready-p (manager server-id)
  "Return true when SERVER-ID has an initialized MCP client."
  (let ((client (mcp-manager-client manager server-id)))
    (and client (mcp-client-initialized-p client))))

(defun mcp-manager-tools (manager &optional server-id)
  "Return manager tool ids in registration order, optionally filtered by server."
  (check-type manager <mcp-manager>)
  (%with-mcp-manager-lock (manager)
    (let ((ids (copy-list (%mcp-manager-tool-order manager))))
      (if server-id
          (let ((normalized (cond ((stringp server-id) server-id)
                                  ((symbolp server-id)
                                   (string-downcase (symbol-name server-id))))))
            (remove-if-not (lambda (tool-id)
                             (let ((entry (gethash tool-id (%mcp-manager-tools-table manager))))
                               (and entry
                                    (string= normalized (getf entry :server-id)))))
                           ids))
          ids))))

(defun %mcp-register-tool (manager server-id tool-id definition handler permission &key kind remote-tool)
  (let ((registry (%mcp-manager-registry manager))
        (executor (%mcp-manager-executor manager))
        (scope (%mcp-manager-tool-scope manager)))
    (unless (and registry executor)
      (error 'invalid-integration-config
             :reason "MCP manager tools require :REGISTRY and :EXECUTOR from MCP-MANAGER-START."))
    (when (nth-value 1 (gethash tool-id (%mcp-manager-tools-table manager)))
      (error 'mcp-protocol-error
             :server-id server-id
             :reason (format nil "MCP tool id collision for ~S." tool-id)))
    (tool-executor-register executor tool-id handler)
    (tool-executor-register-permission executor permission)
    (tool-registry-register registry definition :scope scope)
    (setf (gethash tool-id (%mcp-manager-tools-table manager))
          (list :server-id server-id
                :tool-id tool-id
                :kind kind
                :remote-tool remote-tool
                :definition definition
                :permission permission))
    (setf (%mcp-manager-tool-order manager)
          (append (%mcp-manager-tool-order manager) (list tool-id)))
    (let ((server-tools (gethash server-id (%mcp-manager-server-tools manager))))
      (setf (gethash server-id (%mcp-manager-server-tools manager))
            (append server-tools (list tool-id))))
    tool-id))

(defun %mcp-resource-tool-definitions (server-id config)
  (let ((timeout (mcp-server-config-timeout config)))
    (list
     (make-tool-definition
      :id (mcp-tool-id server-id "list_resources")
      :description (format nil "List resources exposed by MCP server ~A." server-id)
      :parameters '()
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil)
     (make-tool-definition
      :id (mcp-tool-id server-id "read_resource")
      :description (format nil "Read a resource by URI from MCP server ~A." server-id)
      :parameters (list (make-tool-parameter :name :uri
                                             :type 'string
                                             :description "Resource URI."
                                             :required-p t))
      :output-type 'string
      :timeout timeout
      :host-mode :remote
      :concurrency-safety :exclusive
      :side-effect-p nil))))

(defun %mcp-resource-permissions (config server-id)
  (let ((approval (not (mcp-server-config-auto-approve-read-only-p config))))
    (list
     (make-tool-permission :tool-id (mcp-tool-id server-id "list_resources")
                           :risk-level :low
                           :requires-approval-p approval)
     (make-tool-permission :tool-id (mcp-tool-id server-id "read_resource")
                           :risk-level :low
                           :requires-approval-p approval))))

(defun %mcp-install-resource-tools (manager server-id config client)
  (let ((definitions (%mcp-resource-tool-definitions server-id config))
        (permissions (%mcp-resource-permissions config server-id)))
    (destructuring-bind (list-def read-def) definitions
      (destructuring-bind (list-perm read-perm) permissions
        (let ((list-id (tool-definition-id list-def))
              (read-id (tool-definition-id read-def)))
          (%mcp-register-tool
           manager server-id list-id list-def
           (lambda (arguments execution-context)
             (declare (ignore arguments))
             (let* ((token (tool-execution-context-cancellation-token execution-context))
                    (timeout (or (tool-execution-context-timeout execution-context)
                                 (mcp-server-config-timeout config)))
                    (resources (mcp-client-list-resources client
                                                          :cancellation-token token
                                                          :timeout timeout)))
               (%encode-json (%data->json resources))))
           list-perm :kind :resource-list)
          (%mcp-register-tool
           manager server-id read-id read-def
           (lambda (arguments execution-context)
             (let* ((uri (getf arguments :uri))
                    (token (tool-execution-context-cancellation-token execution-context))
                    (timeout (or (tool-execution-context-timeout execution-context)
                                 (mcp-server-config-timeout config))))
               (mcp-client-read-resource client uri
                                         :cancellation-token token
                                         :timeout timeout)))
           read-perm :kind :resource-read))))))

(defun %mcp-install-remote-tool (manager server-id config client remote-tool)
  (let* ((definition (mcp-tool-definition remote-tool
                                          :timeout (mcp-server-config-timeout config)))
         (tool-id (tool-definition-id definition))
         (permission (mcp-tool-permission config remote-tool tool-id))
         (schema (mcp-remote-tool-input-schema remote-tool))
         (tool-name (mcp-remote-tool-name remote-tool)))
    (%mcp-register-tool
     manager server-id tool-id definition
     (lambda (arguments execution-context)
       (let* ((json-args (%tool-args->json arguments schema))
              (token (tool-execution-context-cancellation-token execution-context))
              (timeout (or (tool-execution-context-timeout execution-context)
                           (mcp-server-config-timeout config))))
         (mcp-client-call-tool client tool-name json-args
                               :cancellation-token token
                               :timeout timeout)))
     permission
     :kind :tool
     :remote-tool remote-tool)))

(defun %mcp-install-instructions (manager server-id instructions)
  (when (and instructions
             (plusp (length instructions))
             (%mcp-manager-prompt-registry manager))
    (let* ((registry (%mcp-manager-prompt-registry manager))
           (section (mcp-instructions-section server-id instructions))
           (name (prompt-section-name section)))
      (unless (prompt-registry-find registry name)
        (if (%mcp-manager-prompt-scope manager)
            (prompt-registry-register registry section
                                      :scope (%mcp-manager-prompt-scope manager))
            (prompt-registry-register registry section))))
    instructions))

(defun %mcp-install-lazy-loader (manager server-id config)
  (let* ((tool-id (mcp-tool-id server-id "load_tools"))
         (definition
           (make-tool-definition
            :id tool-id
            :description (format nil "Connect to MCP server ~A and load its tools on demand."
                                 server-id)
            :parameters '()
            :output-type 'string
            :timeout (mcp-server-config-timeout config)
            :host-mode :remote
            :concurrency-safety :exclusive
            :side-effect-p nil))
         (permission (make-tool-permission :tool-id tool-id
                                           :risk-level :low
                                           :requires-approval-p nil)))
    (%mcp-register-tool
     manager server-id tool-id definition
     (lambda (arguments execution-context)
       (declare (ignore arguments execution-context))
       (let ((tools (mcp-manager-load-server manager server-id)))
         (format nil "Loaded MCP server ~A with tools: ~{~A~^, ~}"
                 server-id tools)))
     permission
     :kind :lazy-loader)))

(defun mcp-manager-load-server (manager server-id)
  "Connect to SERVER-ID, negotiate MCP, discover/filter tools, and install them."
  (check-type manager <mcp-manager>)
  (let ((config (mcp-manager-config manager server-id))
        (normalized (cond ((stringp server-id) server-id)
                          ((symbolp server-id) (string-downcase (symbol-name server-id)))
                          (t server-id))))
    (%with-mcp-manager-lock (manager)
      (let ((existing (gethash normalized (%mcp-manager-clients manager))))
        (when (and existing (mcp-client-initialized-p existing))
          (return-from mcp-manager-load-server
            (copy-list (gethash normalized (%mcp-manager-server-tools manager))))))
      (let ((client nil))
        (handler-case
            (progn
              (setf (gethash normalized (%mcp-manager-statuses manager)) :loading)
              (setf client (make-mcp-client config
                                            :http-transport (%mcp-manager-http-transport manager)))
              (mcp-client-connect client)
              (mcp-client-initialize client)
              (let* ((discovered (mcp-client-list-tools client))
                     (allowed '())
                     (blocked '()))
                (dolist (remote-tool discovered)
                  (if (%mcp-tool-allowed-p config (mcp-remote-tool-name remote-tool))
                      (push remote-tool allowed)
                      (push (mcp-remote-tool-name remote-tool) blocked)))
                (setf (gethash normalized (%mcp-manager-discovered manager))
                      (mapcar #'mcp-remote-tool-name discovered)
                      (gethash normalized (%mcp-manager-filtered manager))
                      (nreverse blocked))
                (dolist (remote-tool (nreverse allowed))
                  (%mcp-install-remote-tool manager normalized config client remote-tool))
                (let ((capabilities (mcp-client-capabilities client)))
                  (when (and capabilities
                             (getf capabilities :resources))
                    (%mcp-install-resource-tools manager normalized config client)))
                (%mcp-install-instructions manager normalized
                                           (mcp-client-instructions client))
                (setf (gethash normalized (%mcp-manager-clients manager)) client)
                (remhash normalized (%mcp-manager-last-errors manager))
                (setf (gethash normalized (%mcp-manager-statuses manager)) :ready)
                (copy-list (gethash normalized (%mcp-manager-server-tools manager)))))
          (error (condition)
            (when client
              (ignore-errors (mcp-client-close client)))
            (setf (gethash normalized (%mcp-manager-statuses manager)) :error
                  (gethash normalized (%mcp-manager-last-errors manager))
                  (princ-to-string condition))
            (error condition)))))))

(defun mcp-manager-start (manager &key registry executor scope)
  "Start MANAGER against REGISTRY/EXECUTOR.

Eager servers are initialized and have tools installed. Lazy servers expose a
mcp__<server>__load_tools on-demand loader tool. Per-server errors are recorded
in diagnostics rather than aborting other servers."
  (check-type manager <mcp-manager>)
  (check-type registry <tool-registry>)
  (check-type executor <tool-executor>)
  (when (and scope (not (typep scope '<scope>)))
    (error 'invalid-integration-config
           :reason "MCP manager :SCOPE must be NIL or a <SCOPE>."))
  (%with-mcp-manager-lock (manager)
    (setf (%mcp-manager-registry manager) registry
          (%mcp-manager-executor manager) executor
          (%mcp-manager-tool-scope manager) scope))
  (dolist (server-id (copy-list (%mcp-manager-server-order manager)))
    (let ((config (mcp-manager-config manager server-id)))
      (if (eq (mcp-server-config-tool-loading-policy config) :eager)
          (handler-case
              (mcp-manager-load-server manager server-id)
            (error () nil))
          (handler-case
              (progn
                (setf (gethash server-id (%mcp-manager-statuses manager)) :lazy)
                (%mcp-install-lazy-loader manager server-id config))
            (error (condition)
              (setf (gethash server-id (%mcp-manager-statuses manager)) :error
                    (gethash server-id (%mcp-manager-last-errors manager))
                    (princ-to-string condition)))))))
  manager)

(defun mcp-manager-close (manager)
  "Close all active MCP clients managed by MANAGER."
  (check-type manager <mcp-manager>)
  (%with-mcp-manager-lock (manager)
    (maphash (lambda (server-id client)
               (declare (ignore server-id))
               (ignore-errors (mcp-client-close client)))
             (%mcp-manager-clients manager))
    (clrhash (%mcp-manager-clients manager))
    (loop for server-id in (%mcp-manager-server-order manager)
          for status = (gethash server-id (%mcp-manager-statuses manager))
          when (member status '(:ready :loading) :test #'eq)
            do (setf (gethash server-id (%mcp-manager-statuses manager)) :stopped)))
  manager)

(defun mcp-manager-diagnostics (manager)
  "Return deterministic per-server diagnostics plists."
  (check-type manager <mcp-manager>)
  (%with-mcp-manager-lock (manager)
    (loop for server-id in (%mcp-manager-server-order manager)
          for config = (gethash server-id (%mcp-manager-configs manager))
          for client = (gethash server-id (%mcp-manager-clients manager))
          collect
          (list :id server-id
                :transport (mcp-server-config-transport config)
                :loading-policy (mcp-server-config-tool-loading-policy config)
                :status (gethash server-id (%mcp-manager-statuses manager) :registered)
                :ready-p (and client (mcp-client-initialized-p client))
                :initialized-p (and client (mcp-client-initialized-p client))
                :protocol-version (and client (mcp-client-protocol-version client))
                :server-info (and client (mcp-client-server-info client))
                :capabilities (and client (mcp-client-capabilities client))
                :instructions-present-p (and client
                                             (let ((instructions (mcp-client-instructions client)))
                                               (and instructions (plusp (length instructions)))))
                :discovered-tools (copy-list (gethash server-id (%mcp-manager-discovered manager)))
                :filtered-tools (copy-list (gethash server-id (%mcp-manager-filtered manager)))
                :tools (copy-list (gethash server-id (%mcp-manager-server-tools manager)))
                :last-error (gethash server-id (%mcp-manager-last-errors manager))))))
