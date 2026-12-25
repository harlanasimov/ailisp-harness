(in-package #:ailh-tests)

(in-suite :ailh-integrations)

;;; Helpers

(defun m17-repo-root ()
  (asdf:system-source-directory "ailh"))

(defun m17-mock-script ()
  (namestring (merge-pathnames "t/support/mock-integration-server.lisp" (m17-repo-root))))

(defun m17-sbcl-command ()
  (let* ((argv (first sb-ext:*posix-argv*))
         (probe (and argv (probe-file argv))))
    (cond
      (probe (namestring (truename probe)))
      (t (error "SBCL executable not found in *POSIX-ARGV*.")))))

(defun m17-environment (&key (mode "mcp") (behavior ""))
  (append (list (cons :lang "C")
                (cons :mock_mode mode)
                (cons :mock_behavior behavior)
                (cons :path "/usr/bin:/bin"))
          (let ((home (sb-ext:posix-getenv "HOME")))
            (when home (list (cons :home home))))
          (let ((sbcl-home (sb-ext:posix-getenv "SBCL_HOME")))
            (when sbcl-home (list (cons :sbcl_home sbcl-home))))))

(defun m17-mcp-config (&key (id "mock") (behavior "") (timeout 5)
                              allow-tools deny-tools
                              (loading-policy :eager)
                              (auto-approve-read-only-p t)
                              (require-approval-for-writes-p t))
  (make-mcp-server-config
   :id id
   :transport :stdio
   :command (m17-sbcl-command)
   :arguments (list "--script" (m17-mock-script))
   :working-directory (namestring (m17-repo-root))
   :environment (m17-environment :mode "mcp" :behavior behavior)
   :timeout timeout
   :allow-tools allow-tools
   :deny-tools deny-tools
   :tool-loading-policy loading-policy
   :auto-approve-read-only-p auto-approve-read-only-p
   :require-approval-for-writes-p require-approval-for-writes-p))

(defun m17-lsp-config (workspace &key (id "mocklsp") (behavior "") (timeout 5))
  (make-lsp-server-config
   :id id
   :command (m17-sbcl-command)
   :arguments (list "--script" (m17-mock-script))
   :working-directory (namestring (m17-repo-root))
   :environment (m17-environment :mode "lsp" :behavior behavior)
   :workspace-roots (list (namestring workspace))
   :timeout timeout))

(defun m17-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun m17-json (text)
  (json-decode text))

(defun m17-mcp-json-response (id result)
  (make-json-object (list (cons "jsonrpc" "2.0")
                          (cons "id" id)
                          (cons "result" result))))

(defun m17-mcp-json-error (id code message)
  (make-json-object (list (cons "jsonrpc" "2.0")
                          (cons "id" id)
                          (cons "error"
                                (make-json-object
                                 (list (cons "code" code)
                                       (cons "message" message)))))))

(defun m17-http-tool-descriptor (name &key read-only destructive properties required)
  (make-json-object
   (list (cons "name" name)
         (cons "description" (format nil "HTTP mock tool ~A." name))
         (cons "inputSchema"
               (make-json-object
                (list (cons "type" "object")
                      (cons "properties"
                            (or properties (make-json-object nil)))
                      (cons "required" (make-json-array (or required '()))))))
         (cons "annotations"
               (make-json-object
                (list (cons "readOnlyHint" (if read-only :true :false))
                      (cons "destructiveHint" (if destructive :true :false))))))))

(defun m17-http-tools ()
  (list
   (m17-http-tool-descriptor
    "echo" :read-only t
    :properties (make-json-object
                 (list (cons "text"
                             (make-json-object (list (cons "type" "string"))))))
    :required '("text"))
   (m17-http-tool-descriptor
    "write" :read-only nil :destructive t
    :properties (make-json-object
                 (list (cons "value"
                             (make-json-object (list (cons "type" "string"))))))
    :required '("value"))))

(defun m17-http-text-result (text)
  (make-json-object
   (list (cons "content"
               (make-json-array
                (list (make-json-object
                       (list (cons "type" "text")
                             (cons "text" text))))))
         (cons "isError" :false))))

(defun m17-http-message-response (message)
  (let* ((method (json-object-get message "method" ""))
         (id (json-object-get message "id"))
         (params (json-object-get message "params" nil)))
    (cond
      ((string= method "initialize")
       (m17-mcp-json-response
        id
        (make-json-object
         (list
          (cons "protocolVersion" "2025-03-26")
          (cons "capabilities"
                (make-json-object
                 (list (cons "tools" (make-json-object nil))
                       (cons "resources" (make-json-object nil)))))
          (cons "serverInfo"
                (make-json-object (list (cons "name" "mock-http")
                                        (cons "version" "1.0.0"))))))))
      ((string= method "tools/list")
       (m17-mcp-json-response
        id
        (make-json-object
         (list (cons "tools" (make-json-array (m17-http-tools)))))))
      ((string= method "tools/call")
       (let* ((name (json-object-get params "name" ""))
              (arguments (json-object-get params "arguments" nil)))
         (cond
           ((string= name "echo")
            (m17-mcp-json-response
             id
             (m17-http-text-result
              (format nil "http-echo: ~A"
                      (json-object-get arguments "text" "")))))
           ((string= name "write")
            (m17-mcp-json-response
             id
             (m17-http-text-result
              (format nil "wrote: ~A"
                      (json-object-get arguments "value" "")))))
           (t (m17-mcp-json-error id -32601 "unknown tool")))))
      ((string= method "resources/list")
       (m17-mcp-json-response
        id
        (make-json-object
         (list (cons "resources"
                     (make-json-array
                      (list (make-json-object
                             (list (cons "uri" "file:///http/resource.txt")
                                   (cons "name" "resource.txt"))))))))))
      ((string= method "resources/read")
       (m17-mcp-json-response
        id
        (make-json-object
         (list (cons "contents"
                     (make-json-array
                      (list (make-json-object
                             (list (cons "uri" "file:///http/resource.txt")
                                   (cons "text" "http resource text"))))))))))
      (t (m17-mcp-json-error id -32601 "unknown method")))))

(defun m17-http-sse-response (message)
  (let* ((method (json-object-get message "method" ""))
         (id (json-object-get message "id"))
         (params (json-object-get message "params" nil)))
    (cond
      ((string= method "tools/call")
       (let* ((name (json-object-get params "name" ""))
              (arguments (json-object-get params "arguments" nil)))
         (cond
           ((string= name "echo")
            (m17-mcp-json-response
             id
             (m17-http-text-result
              (format nil "http-sse: ~A"
                      (json-object-get arguments "text" "")))))
           ((string= name "write")
            (m17-mcp-json-response
             id
             (m17-http-text-result
              (format nil "wrote-sse: ~A"
                      (json-object-get arguments "value" "")))))
           (t (m17-mcp-json-error id -32601 "unknown tool")))))
      (t (m17-http-message-response message)))))

(defun m17-http-mcp-handler (request stream)
  (let* ((path (getf request :path))
         (body (getf request :body))
         (message (if (plusp (length body)) (json-decode body) nil)))
    (cond
      ((uiop:string-prefix-p "/error" path)
       (mock-write-response stream :status 500
                            :headers '(("Content-Type" . "application/json"))
                            :body "{\"error\":\"boom\"}"))
      ((uiop:string-prefix-p "/malformed" path)
       (mock-write-response stream :status 200
                            :headers '(("Content-Type" . "application/json"))
                            :body "not-json"))
      ((and (string= (getf request :method) "POST")
            (uiop:string-prefix-p "/slow" path)
            message
            (string= (json-object-get message "method" "") "tools/call"))
       (sleep 0.8)
       (mock-write-response stream :status 200
                            :headers '(("Content-Type" . "application/json"))
                            :body (json-encode
                                   (m17-mcp-json-response
                                    (json-object-get message "id")
                                    (m17-http-text-result "slow")))))
      ((null message)
       (mock-write-response stream :status 400 :body "missing body"))
      ((not (json-object-has-key-p message "id"))
       (mock-write-response stream :status 202 :body ""))
      ((uiop:string-prefix-p "/sse" path)
       (mock-write-sse-headers stream :status 200)
       (mock-sse-event stream (json-encode (m17-http-sse-response message))))
      (t
       (mock-write-response stream :status 200
                            :headers '(("Content-Type" . "application/json"))
                            :body (json-encode (m17-http-message-response message)))))))

(defun m17-http-tool-call-count (server tool-name)
  (count-if
   (lambda (request)
     (let* ((body (getf request :body))
            (message (and body (plusp (length body)) (handler-case (json-decode body)
                                                       (error () nil)))))
       (and message
            (string= (json-object-get message "method" "") "tools/call")
            (let ((params (json-object-get message "params" nil)))
              (and (json-object-p params)
                   (string= (json-object-get params "name" "") tool-name))))))
   (mock-server-requests server)))

(defun m17-http-config (url &key (id "httpmock") (timeout 5)
                                (require-approval-for-writes-p t))
  (make-mcp-server-config
   :id id
   :transport :http
   :url url
   :headers '(("X-Mock-Test" . "yes"))
   :timeout timeout
   :require-approval-for-writes-p require-approval-for-writes-p))

;;; Configuration and schema projection

(test mcp-config-validation-and-tool-projection
  (signals invalid-integration-config
    (make-mcp-server-config :id "bad id" :command (m17-sbcl-command)))
  (signals invalid-integration-config
    (make-mcp-server-config :id "bad" :transport :stdio :command "relative/tool"))
  (signals invalid-integration-config
    (make-mcp-server-config :id "bad" :transport :http :url "/relative"))
  (signals invalid-integration-config
    (make-mcp-server-config :id "bad" :transport :http :url "http://localhost:1/mcp"
                            :command (m17-sbcl-command)))
  (let ((config (make-mcp-server-config
                 :id :Mock_Server
                 :transport :http
                 :url "http://127.0.0.1:9/mcp"
                 :headers '(("X-Test" . "ok"))
                 :timeout 2)))
    (is (string= "mock_server" (mcp-server-config-id config)))
    (is (eq :http (mcp-server-config-transport config)))
    (is (= 2 (mcp-server-config-timeout config)))
    (is (equal '(("X-Test" . "ok")) (mcp-server-config-headers config))))
  (let* ((schema (json-decode
                  "{\"type\":\"object\",\"properties\":{\"a\":{\"type\":\"integer\",\"description\":\"A\"},\"b\":{\"type\":\"string\",\"default\":\"x\"}},\"required\":[\"a\"]}"))
         (annotations (json-decode "{\"readOnlyHint\":false,\"destructiveHint\":true}"))
         (remote (make-instance 'mcp-remote-tool
                                :name "add"
                                :description "Add."
                                :input-schema schema
                                :annotations annotations
                                :server-id "mock"
                                :read-only-p nil
                                :destructive-p t))
         (definition (mcp-tool-definition remote :timeout 3))
         (config (make-mcp-server-config :id "mock" :transport :http
                                         :url "http://127.0.0.1:9/mcp"))
         (permission (mcp-tool-permission config remote)))
    (is (eq :MCP__MOCK__ADD (tool-definition-id definition)))
    (is (eq 'string (tool-definition-output-type definition)))
    (is (eq :remote (tool-definition-host-mode definition)))
    (is (eq :exclusive (tool-definition-concurrency-safety definition)))
    (is (eq t (tool-definition-side-effect-p definition)))
    (is (= 3 (tool-definition-timeout definition)))
    (let ((parameters (tool-definition-parameters definition)))
      (is (= 2 (length parameters)))
      (is (eq :A (tool-parameter-name (first parameters))))
      (is (eq 'integer (tool-parameter-type (first parameters))))
      (is (eq t (tool-parameter-required-p (first parameters))))
      (is (eq :B (tool-parameter-name (second parameters))))
      (is (eq 'string (tool-parameter-type (second parameters))))
      (is (string= "x" (tool-parameter-default (second parameters)))))
    (is (eq :high (tool-permission-risk-level permission)))
    (is (eq t (tool-permission-requires-approval-p permission)))))

;;; MCP stdio client

(test mcp-stdio-client-initialize-discover-call-and-resources
  (let* ((config (m17-mcp-config))
         (client (make-mcp-client config)))
    (unwind-protect
         (progn
           (mcp-client-connect client)
           (mcp-client-initialize client)
           (is (mcp-client-initialized-p client))
           (is (string= "2025-03-26" (mcp-client-protocol-version client)))
           (is (string= "mock-mcp" (getf (mcp-client-server-info client) :name)))
           (is (string= "Use mock MCP tools carefully."
                        (mcp-client-instructions client)))
           (is (getf (mcp-client-capabilities client) :tools))
           (is (getf (mcp-client-capabilities client) :resources))
           (let ((tools (mcp-client-list-tools client)))
             (is (= 7 (length tools)))
             (let ((echo (find "echo" tools
                               :key #'mcp-remote-tool-name :test #'string=))
                   (write (find "write" tools
                                :key #'mcp-remote-tool-name :test #'string=)))
               (is (not (null echo)))
               (is (eq t (mcp-remote-tool-read-only-p echo)))
               (is (not (null write)))
               (is (eq t (mcp-remote-tool-destructive-p write)))))
           (is (string= "echo: hi"
                        (mcp-client-call-tool client "echo"
                                              (list :text "hi"))))
           (is (string= "sum: 5"
                        (mcp-client-call-tool client "add"
                                              (list :a 2 :b 3))))
           (signals mcp-tool-error
             (mcp-client-call-tool client "fail" (list)))
           (signals mcp-protocol-error
             (mcp-client-call-tool client "malformed" (list)))
           (let ((condition
                   (handler-case
                       (progn
                         (mcp-client-call-tool client "missing" (list))
                         nil)
                     (mcp-json-rpc-error (condition) condition))))
             (is (typep condition 'mcp-json-rpc-error))
             (is (= -32601 (mcp-json-rpc-error-code condition))))
           (let ((big (mcp-client-call-tool client "big" (list))))
             (is (> (length big) 6000))
             (is (uiop:string-prefix-p "BIG:" big)))
           (let ((resources (mcp-client-list-resources client)))
             (is (= 1 (length resources)))
             (is (string= "file:///mock/readme.txt"
                          (getf (first resources) :uri))))
           (is (search "mock resource text"
                       (mcp-client-read-resource client "file:///mock/readme.txt")))
           (signals mcp-json-rpc-error
             (mcp-client-read-resource client "file:///missing")))
      (mcp-client-close client))))

(test mcp-stdio-client-pagination-and-protocol-errors
  (let* ((paginated (make-mcp-client
                     (m17-mcp-config :id "paginated" :behavior "paginate")))
         (bad-negotiation (make-mcp-client
                           (m17-mcp-config :id "badneg" :behavior "bad_negotiation")))
         (malformed-init (make-mcp-client
                          (m17-mcp-config :id "badinit" :behavior "malformed_init")))
         (malformed-tools (make-mcp-client
                           (m17-mcp-config :id "badtools" :behavior "malformed_tools"))))
    (unwind-protect
         (progn
           (mcp-client-initialize paginated)
           (is (= 7 (length (mcp-client-list-tools paginated))))
           (signals mcp-negotiation-error (mcp-client-initialize bad-negotiation))
           (signals mcp-protocol-error (mcp-client-initialize malformed-init))
           (mcp-client-initialize malformed-tools)
           (signals mcp-protocol-error (mcp-client-list-tools malformed-tools)))
      (dolist (client (list paginated bad-negotiation malformed-init malformed-tools))
        (ignore-errors (mcp-client-close client))))))

(test mcp-stdio-client-timeout-and-cancellation
  (let* ((config (m17-mcp-config :id "timed" :timeout 5))
         (client (make-mcp-client config)))
    (unwind-protect
         (progn
           (mcp-client-initialize client)
           (signals mcp-timeout
             (mcp-client-call-tool client "slow" (list :delay 1) :timeout 0.2))
           (signals mcp-cancelled
             (mcp-client-call-tool client "echo" (list :text "x")
                                   :cancellation-token (lambda () t))))
      (mcp-client-close client))))

;;; MCP stdio manager

(test mcp-manager-eager-filtering-instructions-and-pipeline
  (let* ((prompt-registry (make-prompt-section-registry))
         (config (m17-mcp-config
                  :id "mock"
                  :allow-tools '("echo" "add" "write")
                  :deny-tools '("write")))
         (manager (make-mcp-manager :servers (list config)
                                    :prompt-registry prompt-registry))
         (registry (make-tool-registry))
         (executor (make-standalone-tool-executor)))
    (unwind-protect
         (progn
           (mcp-manager-start manager :registry registry :executor executor)
           (is (mcp-manager-ready-p manager "mock"))
           (let ((tools (mcp-manager-tools manager)))
             (is (member :MCP__MOCK__ECHO tools))
             (is (member :MCP__MOCK__ADD tools))
             (is (member :MCP__MOCK__LIST_RESOURCES tools))
             (is (member :MCP__MOCK__READ_RESOURCE tools))
             (is (not (member :MCP__MOCK__WRITE tools))))
           (let* ((diagnostics (first (mcp-manager-diagnostics manager)))
                  (discovered (getf diagnostics :discovered-tools))
                  (filtered (getf diagnostics :filtered-tools)))
             (is (eq :ready (getf diagnostics :status)))
             (is (eq t (getf diagnostics :ready-p)))
             (is (member "echo" discovered :test #'string=))
             (is (member "write" filtered :test #'string=))
             (is (getf diagnostics :instructions-present-p)))
           (let ((section (prompt-registry-find prompt-registry
                                                :MCP-INSTRUCTIONS-MOCK)))
             (is (not (null section)))
             (is (string= "Use mock MCP tools carefully."
                          (prompt-section-content section))))
           (let* ((definition (tool-registry-find registry :MCP__MOCK__ECHO))
                  (result
                    (execute-tool-call
                     executor
                     (make-tool-call :id "mcp-1" :name :MCP__MOCK__ECHO
                                     :arguments (list :text "pipeline"))
                     (make-tool-execution-context :definition definition))))
             (is (string= "echo: pipeline" result)))
           (let* ((definition (tool-registry-find registry :MCP__MOCK__READ_RESOURCE))
                  (result
                    (execute-tool-call
                     executor
                     (make-tool-call :id "mcp-res"
                                     :name :MCP__MOCK__READ_RESOURCE
                                     :arguments (list :uri "file:///mock/readme.txt"))
                     (make-tool-execution-context :definition definition))))
             (is (search "mock resource text" result))))
      (mcp-manager-close manager))))

(test mcp-manager-lazy-loading-and-error-diagnostics
  (let* ((lazy-config (m17-mcp-config :id "lazy" :loading-policy :lazy))
         (lazy-manager (make-mcp-manager :servers (list lazy-config)))
         (registry (make-tool-registry))
         (executor (make-standalone-tool-executor))
         (bad-config (m17-mcp-config :id "bad" :behavior "malformed_tools"))
         (bad-manager (make-mcp-manager :servers (list bad-config))))
    (unwind-protect
         (progn
           (mcp-manager-start lazy-manager :registry registry :executor executor)
           (is (equal (list (mcp-tool-id "lazy" "load_tools"))
                      (mcp-manager-tools lazy-manager)))
           (is (not (mcp-manager-ready-p lazy-manager "lazy")))
           (let* ((definition (tool-registry-find registry (mcp-tool-id "lazy" "load_tools")))
                  (result
                    (execute-tool-call
                     executor
                     (make-tool-call :id "load-1" :name (mcp-tool-id "lazy" "load_tools")
                                     :arguments (list))
                     (make-tool-execution-context :definition definition))))
             (is (search "Loaded MCP server lazy" result)))
           (is (mcp-manager-ready-p lazy-manager "lazy"))
           (is (member (mcp-tool-id "lazy" "echo") (mcp-manager-tools lazy-manager)))
           (mcp-manager-start bad-manager :registry (make-tool-registry)
                              :executor (make-standalone-tool-executor))
           (let ((diagnostics (first (mcp-manager-diagnostics bad-manager))))
             (is (eq :error (getf diagnostics :status)))
             (is (not (null (getf diagnostics :last-error))))))
      (mcp-manager-close lazy-manager)
      (mcp-manager-close bad-manager))))

;;; MCP HTTP transport

(test mcp-http-client-json-sse-headers-and-errors
  (with-mock-server (server #'m17-http-mcp-handler)
    (let* ((config (m17-http-config (mock-server-url server "/mcp")))
           (client (make-mcp-client config)))
      (unwind-protect
           (progn
             (mcp-client-connect client)
             (mcp-client-initialize client)
             (is (string= "2025-03-26" (mcp-client-protocol-version client)))
             (is (= 2 (length (mcp-client-list-tools client))))
             (is (string= "http-echo: hi"
                          (mcp-client-call-tool client "echo" (list :text "hi"))))
             (is (search "http resource text"
                         (mcp-client-read-resource client "file:///http/resource.txt")))
             (let* ((requests (mock-server-requests server))
                    (initialize (find-if
                                 (lambda (request)
                                   (search "initialize" (getf request :body)))
                                 requests)))
               (is (not (null initialize)))
               (is (string= "yes"
                            (http-header-value (getf initialize :headers)
                                               "X-Mock-Test")))
               (is (string= "2025-03-26"
                            (http-header-value (getf initialize :headers)
                                               "MCP-Protocol-Version")))
               (is (search "application/json"
                           (http-header-value (getf initialize :headers)
                                              "Accept")))))
        (mcp-client-close client)))
    (let ((sse-client (make-mcp-client
                       (m17-http-config (mock-server-url server "/sse")
                                        :id "httpsse"))))
      (unwind-protect
           (progn
             (mcp-client-initialize sse-client)
             (is (string= "http-sse: hello"
                          (mcp-client-call-tool sse-client "echo"
                                                (list :text "hello"))))
             (is (string= "wrote-sse: v"
                          (mcp-client-call-tool sse-client "write"
                                                (list :value "v")))))
        (mcp-client-close sse-client)))
    (let ((error-client (make-mcp-client
                         (m17-http-config (mock-server-url server "/error")
                                          :id "httperror"))))
      (unwind-protect
           (signals mcp-transport-error (mcp-client-initialize error-client))
        (mcp-client-close error-client)))
    (let ((malformed-client (make-mcp-client
                             (m17-http-config (mock-server-url server "/malformed")
                                              :id "httpbad"))))
      (unwind-protect
           (signals mcp-protocol-error (mcp-client-initialize malformed-client))
        (mcp-client-close malformed-client)))
    (let ((slow-client (make-mcp-client
                        (m17-http-config (mock-server-url server "/slow")
                                         :id "httpslow" :timeout 5))))
      (unwind-protect
           (progn
             (mcp-client-initialize slow-client)
             (is (= 2 (length (mcp-client-list-tools slow-client))))
             (signals mcp-timeout
               (mcp-client-call-tool slow-client "echo" (list :text "slow")
                                     :timeout 0.2)))
        (mcp-client-close slow-client)))))

(test mcp-http-manager-and-pipeline-approval-guards
  (with-mock-server (server #'m17-http-mcp-handler)
    (let* ((config (m17-http-config (mock-server-url server "/mcp")))
           (manager (make-mcp-manager :servers (list config)))
           (registry (make-tool-registry))
           (deny-executor (make-standalone-tool-executor :approval-policy :never)))
      (unwind-protect
           (progn
             (mcp-manager-start manager :registry registry :executor deny-executor)
             (is (member (mcp-tool-id "httpmock" "echo") (mcp-manager-tools manager)))
             (let ((definition (tool-registry-find registry (mcp-tool-id "httpmock" "write"))))
               (signals tool-approval-denied
                 (execute-tool-call
                  deny-executor
                  (make-tool-call :id "deny-1" :name (mcp-tool-id "httpmock" "write")
                                  :arguments (list :value "blocked"))
                  (make-tool-execution-context :definition definition))))
             (is (= 0 (m17-http-tool-call-count server "write"))))
        (mcp-manager-close manager))))
  (with-mock-server (server #'m17-http-mcp-handler)
    (let* ((config (m17-http-config (mock-server-url server "/mcp") :id "httpmock2"))
           (manager (make-mcp-manager :servers (list config)))
           (registry (make-tool-registry))
           (events '())
           (executor (make-standalone-tool-executor
                      :approval-hook (lambda (request)
                                       (declare (ignore request))
                                       t))))
      (unwind-protect
           (progn
             (mcp-manager-start manager :registry registry :executor executor)
             (let ((definition (tool-registry-find registry (mcp-tool-id "httpmock2" "write"))))
               (is (string= "wrote: allowed"
                            (execute-tool-call
                             executor
                             (make-tool-call :id "allow-1" :name (mcp-tool-id "httpmock2" "write")
                                             :arguments (list :value "allowed"))
                             (make-tool-execution-context
                              :definition definition
                              :observer (lambda (event) (push event events))))))
               (is (= 1 (m17-http-tool-call-count server "write")))
               (is (find :permission events
                         :key (lambda (event) (getf event :event))))
               (is (find :approval-request events
                         :key (lambda (event) (getf event :event))))
               (let ((decision (find :approval-decision events
                                     :key (lambda (event) (getf event :event)))))
                 (is (not (null decision)))
                 (is (eq t (getf decision :approved-p))))
               (is (find :side-effect-intent events
                         :key (lambda (event) (getf event :event))))))
        (mcp-manager-close manager))))
  (with-mock-server (server #'m17-http-mcp-handler)
    (let* ((config (m17-http-config (mock-server-url server "/mcp") :id "httpmock3"))
           (manager (make-mcp-manager :servers (list config)))
           (registry (make-tool-registry))
           (executor (make-standalone-tool-executor
                      :approval-hook (lambda (request)
                                       (declare (ignore request))
                                       t)
                      :guards (list (lambda (info)
                                      (declare (ignore info))
                                      nil)))))
      (unwind-protect
           (progn
             (mcp-manager-start manager :registry registry :executor executor)
             (let ((definition (tool-registry-find registry (mcp-tool-id "httpmock3" "echo"))))
               (signals tool-guard-denied
                 (execute-tool-call
                  executor
                  (make-tool-call :id "guard-1" :name (mcp-tool-id "httpmock3" "echo")
                                  :arguments (list :text "blocked"))
                  (make-tool-execution-context :definition definition))))
             (is (= 0 (m17-http-tool-call-count server "echo"))))
        (mcp-manager-close manager)))))

;;; LSP client and manager

(test lsp-client-navigation-errors-timeout-and-cancellation
  (session-with-temp-dir (directory)
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory)))
           (file (m17-write-file (merge-pathnames "sample.lsp" workspace)
                                 "(defun main () 1)\n"))
           (config (m17-lsp-config workspace))
           (client (make-lsp-client config)))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (lsp-client-connect client)
             (lsp-client-initialize client)
             (is (lsp-client-initialized-p client))
             (is (string= "mock-lsp" (getf (lsp-client-server-info client) :name)))
             (let ((definition (m17-json
                                (lsp-client-definition client file 0 0))))
               (is (= 1 (length (json-array-items
                                 (json-object-get definition "locations"))))))
             (let ((references (m17-json
                                (lsp-client-references client file 0 0
                                                       :include-declaration t))))
               (is (= 2 (length (json-array-items
                                 (json-object-get references "locations"))))))
             (let* ((symbols (m17-json (lsp-client-document-symbols client file)))
                    (items (json-array-items (json-object-get symbols "symbols"))))
               (is (= 1 (length items)))
               (is (string= "main" (json-object-get (first items) "name"))))
             (let* ((symbols (m17-json
                              (lsp-client-workspace-symbols client "main")))
                    (items (json-array-items (json-object-get symbols "symbols"))))
               (is (string= "main-symbol" (json-object-get (first items) "name"))))
             (let* ((diagnostics (m17-json (lsp-client-diagnostics client file)))
                    (items (json-array-items
                            (json-object-get diagnostics "diagnostics"))))
               (is (= 1 (length items)))
               (is (string= "mock diagnostic"
                            (json-object-get (first items) "message"))))
             (signals lsp-json-rpc-error
               (lsp-client-request client "bogus/method" (list)))
             (signals lsp-timeout
               (lsp-client-request client "test/slow" (list :delay 1)
                                   :timeout 0.2))
             (signals lsp-cancelled
               (lsp-client-request client "test/slow" (list :delay 1)
                                   :cancellation-token (lambda () t))))
        (lsp-client-close client))
      (let ((malformed (make-lsp-client
                        (m17-lsp-config workspace :id "malformedlsp"
                                        :behavior "malformed"))))
        (unwind-protect
             (progn
               (lsp-client-initialize malformed)
               (signals lsp-protocol-error
                 (lsp-client-definition malformed file 0 0)))
          (lsp-client-close malformed))))))

(test lsp-manager-tools-path-boundaries-and-errors
  (session-with-temp-dir (directory)
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory)))
           (file (m17-write-file (merge-pathnames "sample.lsp" workspace)
                                 "(defun main () 1)\n"))
           (outside (m17-write-file (merge-pathnames "outside.lsp" directory)
                                    "(defun outside () 2)\n"))
           (config (m17-lsp-config workspace))
           (manager (make-lsp-manager :servers (list config)))
           (registry (make-tool-registry))
           (executor (make-standalone-tool-executor)))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (lsp-manager-start manager :registry registry :executor executor)
             (is (member :LSP_DEFINITION (tool-registry-ids registry)))
             (is (member :LSP_REFERENCES (tool-registry-ids registry)))
             (is (member :LSP_DOCUMENT_SYMBOLS (tool-registry-ids registry)))
             (is (member :LSP_WORKSPACE_SYMBOLS (tool-registry-ids registry)))
             (is (member :LSP_DIAGNOSTICS (tool-registry-ids registry)))
             (let* ((diagnostics (first (lsp-manager-diagnostics manager))))
               (is (eq :ready (getf diagnostics :status)))
               (is (eq t (getf diagnostics :ready-p))))
             (let ((definition (tool-registry-find registry :LSP_DEFINITION)))
               (is (search "locations"
                           (execute-tool-call
                            executor
                            (make-tool-call
                             :id "lsp-def"
                             :name :LSP_DEFINITION
                             :arguments (list :server_id "mocklsp"
                                              :path (namestring file)
                                              :line 0
                                              :character 0))
                            (make-tool-execution-context :definition definition))))
               (signals tool-permission-denied
                 (execute-tool-call
                  executor
                  (make-tool-call
                   :id "lsp-outside"
                   :name :LSP_DEFINITION
                   :arguments (list :server_id "mocklsp"
                                    :path (namestring outside)
                                    :line 0
                                    :character 0))
                  (make-tool-execution-context :definition definition)))
               (signals lsp-unknown-server
                 (execute-tool-call
                  executor
                  (make-tool-call
                   :id "lsp-unknown"
                   :name :LSP_DEFINITION
                   :arguments (list :server_id "missing"
                                    :path (namestring file)
                                    :line 0
                                    :character 0))
                  (make-tool-execution-context :definition definition))))
             (let ((definition (tool-registry-find registry :LSP_WORKSPACE_SYMBOLS))
                   (handler (getf (lsp-navigation-tool-handlers manager)
                                  :LSP_WORKSPACE_SYMBOLS)))
               (is (not (null handler)))
               (is (search "main-symbol"
                           (execute-tool-call
                            executor
                            (make-tool-call
                             :id "lsp-ws"
                             :name :LSP_WORKSPACE_SYMBOLS
                             :arguments (list :server_id "mocklsp" :query "main"))
                            (make-tool-execution-context :definition definition))))))
        (lsp-manager-close manager)))))

;;; Durable audit and M10 spill integration

(test mcp-agent-tool-spill-and-durable-session-replay
  (session-with-temp-dir (directory)
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory)))
           (config (m17-mcp-config :id "mock"))
           (manager (make-mcp-manager :servers (list config)))
           (registry (make-tool-registry))
           (executor (make-standalone-tool-executor))
           (store-dir (merge-pathnames "content/" directory))
           (content-store (make-file-content-store :directory store-dir))
           (backend (make-file-session-backend :directory directory))
           (provider (make-fake-provider
                      :id :fake
                      :responses (list (list :tool-calls
                                             (list (list :id "big-1"
                                                         :name :MCP__MOCK__BIG
                                                         :arguments '())))
                                       "done")))
           (context (make-context))
           (meter (make-token-meter
                   :model "mock-model"
                   :budget (make-context-budget :context-window 100000)))
           (governor (make-standalone-context-governor
                      :token-meter meter
                      :spill-policy (make-spill-policy
                                     :max-inline-bytes 40
                                     :preview-bytes 10)
                      :content-store content-store)))
      (ensure-directories-exist workspace)
      (install-provider-registry
       context
       (make-provider-registry :providers (list provider)))
      (install-default-model-gateway context)
      (unwind-protect
           (progn
             (mcp-manager-start manager :registry registry :executor executor)
             (let* ((agent (make-standalone-agent
                            :context context
                            :provider-id :fake
                            :model "mock-model"
                            :conversation (make-conversation
                                           :system-prompt "sys"
                                           :messages (list (make-user-message "run big")))
                            :tool-registry registry
                            :tool-executor executor
                            :context-controller governor))
                    (result (run-agent agent)))
               (is (eq :completed (agent-run-result-stop-reason result)))
               (let* ((events (session-log-events (agent-event-log agent)))
                      (tool-result (find-if (lambda (event)
                                              (typep event 'tool-result-event))
                                            events))
                      (artifact-event (find-if (lambda (event)
                                                 (typep event 'artifact-event))
                                               events))
                      (observation (tool-result-event-observation tool-result)))
                 (is (typep tool-result 'tool-result-event))
                 (is (typep artifact-event 'artifact-event))
                 (is (search "artifact://" observation))
                 (is (search "BIG:" (content-store-get
                                     content-store
                                     (artifact-event-locator artifact-event))))
                 (let ((handle (open-session-handle backend "mcp-spill" :mode :write)))
                   (unwind-protect
                        (progn
                          (session-handle-append-events handle events)
                          (session-handle-flush handle))
                     (session-handle-close handle)))
                 (let ((reader (open-session-handle backend "mcp-spill" :mode :read)))
                   (unwind-protect
                        (let* ((replayed-log (session-handle-log reader))
                               (replayed-events (session-log-events replayed-log))
                               (replayed-artifact
                                 (find-if (lambda (event)
                                            (typep event 'artifact-event))
                                          replayed-events))
                               (messages (session-log-model-messages replayed-log)))
                          (is (typep replayed-artifact 'artifact-event))
                          (is (string= (artifact-event-locator artifact-event)
                                       (artifact-event-locator replayed-artifact)))
                          (is (some (lambda (message)
                                      (and (eq :tool (message-role message))
                                           (search (artifact-event-locator artifact-event)
                                                   (message-content message))))
                                    messages))
                          (let ((pruned (prune-tool-results replayed-log :keep-recent 0)))
                            (is (compaction-result-compacted-p pruned))
                            (is (eq :prune (compaction-result-strategy pruned)))
                            (is (not (null (compaction-result-pruned-sequences pruned))))))
                     (session-handle-close reader)))))
        (mcp-manager-close manager))))))
