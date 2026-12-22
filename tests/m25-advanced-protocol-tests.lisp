(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.integrations.m25)

;;; Helpers

(defun m254-mcp-config (&key (id "mock") (behavior "") (timeout 5)
                             allow-tools deny-tools
                             (loading-policy :eager)
                             (auto-approve-read-only-p t)
                             (require-approval-for-writes-p t)
                             authorization roots
                             (sampling-policy :disabled)
                             (sampling-max-tokens 1024)
                             (elicitation-policy :disabled))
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
   :require-approval-for-writes-p require-approval-for-writes-p
   :authorization authorization
   :roots roots
   :sampling-policy sampling-policy
   :sampling-max-tokens sampling-max-tokens
   :elicitation-policy elicitation-policy))

(defun m254-lsp-config (workspace &key (id "mocklsp") (behavior "") (timeout 5))
  (m17-lsp-config workspace :id id :behavior behavior :timeout timeout))

(defun m254-call (name arguments definition &key approval-policy approval-hook
                                            question-hook observer)
  (let ((executor (make-tool-executor :approval-policy (or approval-policy :ask)
                                      :approval-hook approval-hook
                                      :question-hook question-hook)))
    (execute-tool-call
     executor
     (make-tool-call :id (format nil "m254-~A" name)
                     :name name
                     :arguments arguments)
     (make-tool-execution-context :definition definition :observer observer))))

;;; MCP configuration and OAuth/remote authorization

(test m254-mcp-advanced-config-validation-and-schema
  (session-with-temp-dir (directory)
    (let* ((root (uiop:ensure-directory-pathname
                  (merge-pathnames "code-root/" directory)))
           (workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory))))
      (ensure-directories-exist root)
      (ensure-directories-exist workspace)
      (signals invalid-integration-config
        (make-mcp-server-config :id "stdio-auth" :command (m17-sbcl-command)
                                :authorization '(:type :bearer :token-env "MCP_TOKEN")))
      (signals invalid-integration-config
        (make-mcp-server-config :id "auth-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :authorization '(:type :bearer)))
      (signals invalid-integration-config
        (make-mcp-server-config :id "auth-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :authorization '(:type :bearer :token-env "MCP_TOKEN"
                                                 :token-url "https://example.test/token")))
      (signals invalid-integration-config
        (make-mcp-server-config :id "oauth-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :authorization '(:type :oauth-client-credentials
                                                 :client-id "client")))
      (signals invalid-integration-config
        (make-mcp-server-config :id "oauth-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :authorization '(:type :oauth-client-credentials
                                                 :token-url "http://user@127.0.0.1:9/token"
                                                 :client-id "client")))
      (signals invalid-integration-config
        (make-mcp-server-config :id "oauth-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :authorization '(:type :oauth-client-credentials
                                                 :token-url "http://127.0.0.1:9/token"
                                                 :client-id "client"
                                                 :client-auth-method :weird)))
      (signals invalid-integration-config
        (make-mcp-server-config :id "conflict" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :headers '(("Authorization" . "Bearer raw"))
                                :authorization '(:type :bearer :token-env "MCP_TOKEN")))
      (signals invalid-integration-config
        (make-mcp-server-config :id "roots-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :roots (list "/definitely/missing/root")))
      (signals invalid-integration-config
        (make-mcp-server-config :id "sample-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :sampling-policy :sometimes))
      (signals invalid-integration-config
        (make-mcp-server-config :id "sample-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :sampling-max-tokens 0))
      (signals invalid-integration-config
        (make-mcp-server-config :id "elicit-bad" :transport :http
                                :url "http://127.0.0.1:9/mcp"
                                :elicitation-policy :always))
      (let ((config (make-mcp-server-config
                     :id "advanced"
                     :transport :http
                     :url "http://127.0.0.1:9/mcp"
                     :authorization '(:type :oauth-client-credentials
                                      :token-url "http://127.0.0.1:9/token"
                                      :client-id "client-id"
                                      :client-secret-env "MCP_SECRET"
                                      :scope "read")
                     :roots (list (namestring root))
                     :sampling-policy :allow
                     :sampling-max-tokens 256
                     :elicitation-policy :ask)))
        (is (equal '(:type :oauth-client-credentials
                     :token-url "http://127.0.0.1:9/token"
                     :client-id "client-id"
                     :client-auth-method :body
                     :timeout 30
                     :client-secret-env "MCP_SECRET"
                     :scope "read")
                   (mcp-server-config-authorization config)))
        (is (= 1 (length (mcp-server-config-roots config))))
        (is (string= "code-root" (getf (first (mcp-server-config-roots config)) :name)))
        (is (uiop:string-prefix-p "file://"
                                  (getf (first (mcp-server-config-roots config)) :uri)))
        (is (eq :allow (mcp-server-config-sampling-policy config)))
        (is (= 256 (mcp-server-config-sampling-max-tokens config)))
        (is (eq :ask (mcp-server-config-elicitation-policy config)))
        (let* ((runtime-config
                 (runtime-config-from-profile-plist
                  (list :id "m254"
                        :workspace-root (namestring workspace)
                        :mcp-servers
                        (list (list :id "advanced"
                                    :transport :http
                                    :url "http://127.0.0.1:9/mcp"
                                    :authorization '(:type :bearer
                                                     :token-env "MCP_TOKEN")
                                    :roots '("code-root")
                                    :sampling-policy :allow
                                    :sampling-max-tokens 128
                                    :elicitation-policy :ask)))
                  :base-directory directory))
               (effective (runtime-config-effective-plist runtime-config))
               (server (first (getf effective :mcp-servers)))
               (printed (with-standard-io-syntax
                          (let ((*print-readably* t)
                                (*package* (find-package '#:keyword)))
                            (prin1-to-string effective)))))
          (is (equal '(:type :bearer :token-env "MCP_TOKEN" :timeout 30)
                     (getf server :authorization)))
          (is (search ":SAMPLING-POLICY :ALLOW" printed))
          (is (search ":ELICITATION-POLICY :ASK" printed))
          (is (search ":ROOTS" printed))
          (is (find :authorization (getf (runtime-config-schema) :mcp-server)
                    :key (lambda (entry) (getf entry :key)))))))))

(test m254-mcp-authorization-provider-bearer-and-oauth
  (let* ((env (list (cons "MCP_TOKEN" "secret-xyz")))
         (provider (make-mcp-authorization-provider
                    '(:type :bearer :token-env "MCP_TOKEN")
                    :server-id "mock"
                    :getenv (lambda (name)
                              (and (string= name (car (first env)))
                                   (cdr (first env)))))))
    (is (string= "Bearer secret-xyz"
                 (cdr (assoc "Authorization" (mcp-authorization-headers provider)
                             :test #'string=))))
    (is (not (search "secret-xyz"
                     (with-standard-io-syntax
                       (let ((*print-readably* t))
                         (prin1-to-string (mcp-authorization-description provider)))))))
    (setf (cdr (first env)) nil)
    (signals mcp-authorization-error (mcp-authorization-headers provider)))
  (with-mock-server (server
                     (lambda (request stream)
                       (let ((path (getf request :path))
                             (body (getf request :body)))
                         (cond
                           ((uiop:string-prefix-p "/token" path)
                            (mock-write-response
                             stream
                             :status 200
                             :headers '(("Content-Type" . "application/json"))
                             :body (if (search "grant_type=refresh_token" body)
                                       "{\"access_token\":\"refreshed-token\",\"token_type\":\"Bearer\",\"expires_in\":3600}"
                                       "{\"access_token\":\"client-token\",\"token_type\":\"Bearer\",\"expires_in\":3600}")))
                           ((uiop:string-prefix-p "/bad-token" path)
                            (mock-write-response stream :status 401
                                                 :headers '(("Content-Type" . "application/json"))
                                                 :body "{\"error\":\"invalid_client\",\"secret\":\"client-secret-value\"}"))
                           (t (mock-write-response stream :status 404 :body ""))))))
    (let* ((getenv (lambda (name)
                     (cond ((string= name "MCP_SECRET") "client-secret-value")
                           ((string= name "MCP_REFRESH") "refresh-value")
                           (t nil))))
           (provider (make-mcp-authorization-provider
                      (list :type :oauth-client-credentials
                            :token-url (mock-server-url server "/token")
                            :client-id "client-id"
                            :client-secret-env "MCP_SECRET"
                            :scope "read")
                      :server-id "mock"
                      :getenv getenv)))
      (is (string= "Bearer client-token"
                   (cdr (assoc "Authorization" (mcp-authorization-headers provider)
                               :test #'string=))))
      (is (string= "Bearer client-token"
                   (cdr (assoc "Authorization" (mcp-authorization-headers provider)
                               :test #'string=))))
      (mcp-authorization-invalidate provider)
      (is (string= "Bearer client-token"
                   (cdr (assoc "Authorization" (mcp-authorization-headers provider)
                               :test #'string=))))
      (let ((requests (mock-server-requests server)))
        (is (= 2 (length requests)))
        (is (search "grant_type=client_credentials" (getf (second requests) :body)))
        (is (search "client_id=client-id" (getf (second requests) :body)))
        (is (search "scope=read" (getf (second requests) :body)))
        (is (search "client-secret-value" (getf (second requests) :body)))))
    (let ((refresh-provider
            (make-mcp-authorization-provider
             (list :type :oauth-refresh
                   :token-url (mock-server-url server "/token")
                   :client-id "client-id"
                   :client-secret-env "MCP_SECRET"
                   :refresh-token-env "MCP_REFRESH")
             :server-id "mock"
             :getenv (lambda (name)
                       (cond ((string= name "MCP_SECRET") "client-secret-value")
                             ((string= name "MCP_REFRESH") "refresh-value")
                             (t nil))))))
      (is (string= "Bearer refreshed-token"
                   (cdr (assoc "Authorization" (mcp-authorization-headers refresh-provider)
                               :test #'string=)))))
    (let ((bad-provider
            (make-mcp-authorization-provider
             (list :type :oauth-client-credentials
                   :token-url (mock-server-url server "/bad-token")
                   :client-id "client-id"
                   :client-secret-env "MCP_SECRET")
             :server-id "mock"
             :getenv (lambda (name)
                       (and (string= name "MCP_SECRET") "client-secret-value")))))
      (let ((condition
              (handler-case
                  (progn (mcp-authorization-headers bad-provider) nil)
                (mcp-authorization-error (condition) condition))))
        (is (typep condition 'mcp-authorization-error))
        (is (not (search "client-secret-value" (princ-to-string condition))))
        (is (string= "mock" (mcp-error-server-id condition)))))))

(test m254-mcp-http-authorization-401-retry
  (let ((token-count 0)
        (force-401 t)
        (auth-headers '()))
    (with-mock-server
        (server
         (lambda (request stream)
           (let ((path (getf request :path))
                 (body (getf request :body))
                 (auth (http-header-value (getf request :headers) "Authorization")))
             (cond
               ((uiop:string-prefix-p "/token" path)
                (incf token-count)
                (mock-write-response
                 stream :status 200
                 :headers '(("Content-Type" . "application/json"))
                 :body (format nil "{\"access_token\":\"tok-~D\",\"token_type\":\"Bearer\",\"expires_in\":3600}"
                               token-count)))
               ((uiop:string-prefix-p "/mcp" path)
                (push auth auth-headers)
                (let* ((message (json-decode body))
                       (method (json-object-get message "method" ""))
                       (id (json-object-get message "id" nil)))
                  (cond
                    ((or (null auth) (not (search "Bearer tok-" auth)))
                     (mock-write-response stream :status 401
                                          :headers '(("WWW-Authenticate" . "Bearer"))
                                          :body ""))
                    ((and (string= method "tools/call") force-401)
                     (setf force-401 nil)
                     (mock-write-response stream :status 401
                                          :headers '(("WWW-Authenticate" . "Bearer"))
                                          :body ""))
                    ((string= method "initialize")
                     (mock-write-response
                      stream :status 200
                      :headers '(("Content-Type" . "application/json"))
                      :body (json-encode
                             (m17-mcp-json-response
                              id
                              (make-json-object
                               (list (cons "protocolVersion" "2025-03-26")
                                     (cons "capabilities"
                                           (make-json-object
                                            (list (cons "tools" (make-json-object nil)))))
                                     (cons "serverInfo"
                                           (make-json-object
                                            (list (cons "name" "auth-mock"))))))))))
                    ((string= method "tools/list")
                     (mock-write-response
                      stream :status 200
                      :headers '(("Content-Type" . "application/json"))
                      :body (json-encode
                             (m17-mcp-json-response
                              id
                              (make-json-object
                               (list (cons "tools"
                                           (make-json-array
                                            (list (m17-http-tool-descriptor
                                                   "echo" :read-only t
                                                   :properties (make-json-object
                                                                (list (cons "text"
                                                                            (make-json-object
                                                                             (list (cons "type" "string"))))))
                                                   :required '("text")))))))))))
                    ((string= method "tools/call")
                     (mock-write-response
                      stream :status 200
                      :headers '(("Content-Type" . "application/json"))
                      :body (json-encode
                             (m17-mcp-json-response
                              id
                              (m17-http-text-result "authorized echo")))))
                    (t (mock-write-response stream :status 200
                                            :headers '(("Content-Type" . "application/json"))
                                            :body (json-encode
                                                   (m17-mcp-json-error id -32601 "unknown")))))))
               (t (mock-write-response stream :status 404 :body ""))))))
      (let* ((config (make-mcp-server-config
                      :id "authhttp" :transport :http
                      :url (mock-server-url server "/mcp")
                      :authorization (list :type :oauth-client-credentials
                                           :token-url (mock-server-url server "/token")
                                           :client-id "client-id"
                                           :client-secret-env "MCP_SECRET")
                      :timeout 5))
             (client (make-mcp-client
                      config
                      :getenv (lambda (name)
                                (and (string= name "MCP_SECRET") "secret-value")))))
        (unwind-protect
             (progn
               (mcp-client-initialize client)
               (is (string= "authorized echo"
                            (mcp-client-call-tool client "echo" (list :text "hi"))))
               (is (= 2 token-count))
               (is (>= (length auth-headers) 4))
               (is (some (lambda (value) (search "Bearer tok-2" value)) auth-headers)))
          (mcp-client-close client))))))

;;; MCP prompt templates, elicitation, subscriptions, roots, and sampling

(test m254-mcp-prompts-and-manager-prompt-tools
  (let* ((config (m254-mcp-config :id "prompts" :behavior "advanced"
                                  :allow-tools '("echo" "server_callback")))
         (client (make-mcp-client config)))
    (unwind-protect
         (progn
           (mcp-client-initialize client)
           (is (getf (mcp-client-capabilities client) :prompts))
           (is (getf (mcp-client-capabilities client) :resources))
           (let ((prompts (mcp-client-list-prompts client)))
             (is (= 2 (length prompts)))
             (let ((analyze (find "analyze" prompts
                                  :key (lambda (entry) (getf entry :name))
                                  :test #'string=)))
               (is (not (null analyze)))
               (is (= 2 (length (getf analyze :arguments))))
               (is (string= "symbol" (getf (first (getf analyze :arguments)) :name)))
               (is (getf (first (getf analyze :arguments)) :required-p)))
             (let ((text (mcp-client-get-prompt
                          client "analyze"
                          :arguments (list :symbol "AAPL" :style "detailed"))))
               (is (search "Analyze AAPL in detailed style." text))
               (is (search "Mock prompt response." text))
               (is (search "[user]" text))
               (is (search "[assistant]" text)))
             (is (search "Digest this."
                         (mcp-client-get-prompt client "digest")))
             (signals mcp-json-rpc-error
               (mcp-client-get-prompt client "analyze" :arguments nil))))
      (mcp-client-close client)))
  (let* ((manager (make-mcp-manager
                   :servers (list (m254-mcp-config
                                   :id "prompts" :behavior "advanced"
                                   :allow-tools '("echo" "server_callback")))))
         (registry (make-tool-registry))
         (executor (make-tool-executor)))
    (unwind-protect
         (progn
           (mcp-manager-start manager :registry registry :executor executor)
           (let ((tools (mcp-manager-tools manager)))
             (is (member (mcp-tool-id "prompts" "list_prompts") tools))
             (is (member (mcp-tool-id "prompts" "get_prompt") tools))
             (is (member (mcp-tool-id "prompts" "subscribe_resource") tools))
             (is (member (mcp-tool-id "prompts" "unsubscribe_resource") tools))
             (is (member (mcp-tool-id "prompts" "poll_notifications") tools)))
           (let* ((list-def (tool-registry-find registry (mcp-tool-id "prompts" "list_prompts")))
                  (list-json (json-decode
                              (execute-tool-call
                               executor
                               (make-tool-call :id "p-list" :name (mcp-tool-id "prompts" "list_prompts")
                                               :arguments nil)
                               (make-tool-execution-context :definition list-def))))
                  (names (map 'list (lambda (item) (json-object-get item "name"))
                              (json-array-items list-json)))
                  (get-def (tool-registry-find registry (mcp-tool-id "prompts" "get_prompt")))
                  (result (execute-tool-call
                           executor
                           (make-tool-call :id "p-get" :name (mcp-tool-id "prompts" "get_prompt")
                                           :arguments (list :name "analyze"
                                                            :arguments '(:symbol "MSFT"
                                                                         :style "brief")))
                           (make-tool-execution-context :definition get-def))))
             (is (equal '("analyze" "digest") names))
             (is (search "Analyze MSFT in brief style." result))
             ;; The tool schema accepts an alist of string arguments as well.
             (is (search "Analyze NVDA in concise style."
                         (execute-tool-call
                          executor
                          (make-tool-call :id "p-get-2" :name (mcp-tool-id "prompts" "get_prompt")
                                          :arguments (list :name "analyze"
                                                           :arguments '(("symbol" . "NVDA"))))
                          (make-tool-execution-context :definition get-def))))))
      (mcp-manager-close manager))))

(test m254-mcp-resource-subscriptions-and-roots
  (session-with-temp-dir (directory)
    (let* ((root (uiop:ensure-directory-pathname
                  (merge-pathnames "mcp-root/" directory))))
      (ensure-directories-exist root)
      (let* ((config (m254-mcp-config :id "sub" :behavior "advanced"
                                      :roots (list (namestring root))
                                      :allow-tools '("echo" "server_callback")))
             (client (make-mcp-client config)))
      (unwind-protect
           (progn
             (mcp-client-initialize client)
             (is (= 1 (length (mcp-client-roots client))))
             (let ((subscribed (mcp-client-subscribe-resource
                                client "file:///mock/readme.txt")))
               (is (getf subscribed :subscribed)))
             (let ((notifications (mcp-client-notifications client)))
               (is (= 1 (length notifications)))
               (is (string= "notifications/resources/updated"
                            (getf (first notifications) :method))))
             (let ((polled (mcp-client-poll-notifications client :timeout 0)))
               (is (= 1 (length polled)))
               (is (= 0 (length (mcp-client-notifications client)))))
             (let ((unsubscribed (mcp-client-unsubscribe-resource
                                  client "file:///mock/readme.txt")))
               (is (not (getf unsubscribed :subscribed))))
             (let ((roots-response
                     (mcp-client-call-tool client "server_callback"
                                           (list :action "roots"))))
               (is (search "roots-response:" roots-response))
               (is (search "file://" roots-response))
               (is (search "mcp-root" roots-response)))
             (is (= 1 (length (mcp-client-set-roots
                               client (list (namestring root)))))))
        (mcp-client-close client)))
    (let* ((manager (make-mcp-manager
                     :servers (list (m254-mcp-config
                                     :id "sub" :behavior "advanced"
                                     :roots (list (namestring root))
                                     :allow-tools '("echo" "server_callback")))))
           (registry (make-tool-registry))
           (executor (make-tool-executor)))
      (ensure-directories-exist root)
      (unwind-protect
           (progn
             (mcp-manager-start manager :registry registry :executor executor)
             (let ((subscribe-def (tool-registry-find
                                   registry (mcp-tool-id "sub" "subscribe_resource")))
                   (poll-def (tool-registry-find
                              registry (mcp-tool-id "sub" "poll_notifications")))
                   (unsubscribe-def (tool-registry-find
                                     registry (mcp-tool-id "sub" "unsubscribe_resource"))))
               (is (search "\"subscribed\":true"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "sub-1"
                                            :name (mcp-tool-id "sub" "subscribe_resource")
                                            :arguments (list :uri "file:///mock/readme.txt"))
                            (make-tool-execution-context :definition subscribe-def))))
               (let ((poll-json (json-decode
                                 (execute-tool-call
                                  executor
                                  (make-tool-call :id "poll-1"
                                                  :name (mcp-tool-id "sub" "poll_notifications")
                                                  :arguments (list :timeout 0))
                                  (make-tool-execution-context :definition poll-def)))))
                 (is (= 1 (json-object-get poll-json "count")))
                 (is (string= "notifications/resources/updated"
                              (json-object-get
                               (first (json-array-items
                                       (json-object-get poll-json "notifications")))
                               "method"))))
               (is (search "\"subscribed\":false"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "unsub-1"
                                            :name (mcp-tool-id "sub" "unsubscribe_resource")
                                            :arguments (list :uri "file:///mock/readme.txt"))
                            (make-tool-execution-context :definition unsubscribe-def)))))
             (let ((diagnostics (first (mcp-manager-diagnostics manager))))
               (is (equal (list (list :uri (getf (first (mcp-client-roots
                                                          (mcp-manager-client manager "sub")))
                                                  :uri)
                                      :name "mcp-root"))
                                (getf diagnostics :roots))))
             (is (search "mcp-root"
                         (getf (first (mcp-manager-set-roots
                                       manager "sub" (list (namestring root))))
                               :uri))))
        (mcp-manager-close manager))))))

(test m254-mcp-elicitation-sampling-and-runtime-wiring
  (let* ((sampling-request nil)
         (config (m254-mcp-config
                  :id "callbacks" :behavior "advanced"
                  :sampling-policy :allow :sampling-max-tokens 128
                  :elicitation-policy :ask
                  :allow-tools '("echo" "server_callback")))
         (client (make-mcp-client
                  config
                  :sampling-handler
                  (lambda (request)
                    (setf sampling-request request)
                    (list :role "assistant"
                          :content (format nil "SAMPLE:~A:~A"
                                           (getf request :max-tokens)
                                           (getf (first (getf request :messages)) :text))
                          :model "test-model"))
                  :elicitation-handler
                  (lambda (request)
                    (declare (ignore request))
                    (list :action "accept" :content '(:answer "handler-answer"))))))
    (unwind-protect
         (progn
           (mcp-client-initialize client)
           (let ((caps (mcp-client-call-tool client "server_callback"
                                             (list :action "client_caps"))))
             (is (search "\"sampling\"" caps))
             (is (search "\"elicitation\"" caps))
             (is (search "\"roots\"" caps))
             (is (search "\"prompts\"" caps)))
           (let ((result (mcp-client-call-tool client "server_callback"
                                               (list :action "sample"))))
             (is (search "sampling-response:" result))
             (is (search "SAMPLE:128:Summarize sample." result))
             (is (search "test-model" result))
             (is (string= "Summarize sample."
                          (getf (first (getf sampling-request :messages)) :text)))
             (is (string= "Be concise." (getf sampling-request :system-prompt)))
             (is (= 128 (getf sampling-request :max-tokens))))
           (let ((result (mcp-client-call-tool client "server_callback"
                                               (list :action "elicit"))))
             (is (search "elicit-response:" result))
             (is (search "\"action\":\"accept\"" result))
             (is (search "handler-answer" result)))
           (let ((result (mcp-client-call-tool client "server_callback"
                                               (list :action "elicit_invalid"))))
             (is (search "elicit-response:" result))
             (is (search "-32602" result)))
           (let ((result (mcp-client-call-tool client "server_callback"
                                               (list :action "sample_invalid"))))
             (is (search "sampling-response:" result))
             (is (search "-32602" result))))
      (mcp-client-close client)))
  (let* ((disabled-client (make-mcp-client
                           (m254-mcp-config :id "disabled" :behavior "advanced"
                                            :allow-tools '("server_callback"))))
         (asked-p nil))
    (unwind-protect
         (progn
           (mcp-client-initialize disabled-client)
           (let ((caps (mcp-client-call-tool disabled-client "server_callback"
                                             (list :action "client_caps"))))
             (is (not (search "\"sampling\"" caps)))
             (is (not (search "\"elicitation\"" caps))))
           (let ((result (mcp-client-call-tool disabled-client "server_callback"
                                               (list :action "sample"))))
             (is (search "sampling-response:" result))
             (is (search "\"error\"" result))
             (is (search "-32601" result)))
           (let ((result (mcp-client-call-tool disabled-client "server_callback"
                                               (list :action "elicit"))))
             (is (search "elicit-response:" result))
             (is (search "\"error\"" result))
             (is (search "-32601" result)))
           (is (not asked-p)))
      (mcp-client-close disabled-client)))
  ;; Manager pipeline elicitation through the tool question hook.
  (let* ((manager (make-mcp-manager
                   :servers (list (m254-mcp-config
                                   :id "elicit" :behavior "advanced"
                                   :elicitation-policy :ask
                                   :allow-tools '("echo" "server_callback")))))
         (registry (make-tool-registry))
         (prompt-text nil)
         (executor (make-tool-executor
                    :question-hook (lambda (request)
                                     (setf prompt-text
                                           (question-request-prompt request))
                                     "{\"answer\":\"42\"}"))))
    (unwind-protect
         (progn
           (mcp-manager-start manager :registry registry :executor executor)
           (let* ((definition (tool-registry-find
                               registry (mcp-tool-id "elicit" "server_callback")))
                  (result (execute-tool-call
                           executor
                           (make-tool-call :id "elicit-1"
                                           :name (mcp-tool-id "elicit" "server_callback")
                                           :arguments (list :action "elicit"))
                           (make-tool-execution-context :definition definition))))
             (is (search "elicit-response:" result))
             (is (search "\"action\":\"accept\"" result))
             (is (search "42" result))
             (is (search "MCP server elicit" prompt-text))
             (is (search "answer" prompt-text))))
      (mcp-manager-close manager)))
  ;; Runtime provider-backed sampling handler.
  (let* ((provider (make-fake-provider
                    :id :fake :responses (list "runtime sampled response")))
         (context (make-context))
         (runtime nil))
    (install-provider-registry
     context (make-provider-registry :providers (list provider)))
    (unwind-protect
         (let* ((config (runtime-config-from-profile-plist
                         (list :id "m254"
                               :mcp-servers
                               (list (list :id "mock"
                                           :transport :stdio
                                           :command (m17-sbcl-command)
                                           :arguments (list "--script" (m17-mock-script))
                                           :environment (m17-environment :mode "mcp"
                                                                         :behavior "advanced")
                                           :working-directory (namestring (m17-repo-root))
                                           :timeout 5
                                           :allow-tools '("server_callback")
                                           :sampling-policy :allow
                                           :sampling-max-tokens 128)))
                         :base-directory (uiop:temporary-directory)))
                (runtime (setf runtime
                               (make-runtime :context context :config config
                                             :mcp-sampling-model "runtime-model")))
                (registry (runtime-tool-registry runtime))
                (executor (runtime-tool-executor runtime))
                (definition (tool-registry-find registry
                                                (mcp-tool-id "mock" "server_callback")))
                (result (execute-tool-call
                         executor
                         (make-tool-call :id "mcp-sample"
                                         :name (mcp-tool-id "mock" "server_callback")
                                         :arguments (list :action "sample"))
                         (make-tool-execution-context :definition definition)))
                (calls (fake-provider-calls provider)))
           (is (search "sampling-response:" result))
           (is (search "runtime sampled response" result))
           (is (= 1 (length calls)))
           (let* ((call (first calls))
                  (request (getf call :request)))
             (is (string= "runtime-model" (completion-request-model request)))
             (is (= 128 (completion-request-max-tokens request)))
             (is (string= "Be concise." (message-content (first (completion-request-messages request))))))
           (let* ((diagnostics (runtime-diagnostics runtime))
                  (entry (first (getf diagnostics :mcp))))
             (is (eq :allow (getf entry :sampling-policy)))
             (is (= 128 (getf entry :sampling-max-tokens)))
             (is (eq :disabled (getf entry :elicitation-policy)))))
      (when runtime (runtime-close runtime)))))

;;; LSP document synchronization and edit tools

(test m254-lsp-client-document-sync-format-rename
  (session-with-temp-dir (directory)
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory)))
           (file (m17-write-file
                  (merge-pathnames "sample.lsp" workspace)
                  "(defun old-name ()\n  (+ 1 2))\n"))
           (config (m254-lsp-config workspace))
           (client (make-lsp-client config)))
      (unwind-protect
           (progn
             (lsp-client-connect client)
             (lsp-client-initialize client)
             (let ((opened (lsp-client-did-open client file)))
               (is (= 0 (getf opened :version)))
               (is (string= (namestring (truename file)) (getf opened :path))))
             (is (= 1 (length (lsp-client-open-documents client))))
             (signals lsp-protocol-error (lsp-client-did-open client file))
             (let ((changed (lsp-client-did-change
                             client file
                             :text "(defun old-name ()\n  (+ 1 2)) ; c\n")))
               (is (= 1 (getf changed :version))))
             (signals lsp-protocol-error
               (lsp-client-did-change client file :version 0))
             (let ((edits (lsp-client-format-edits client file 2 t)))
               (is (= 1 (length edits)))
               (is (string= "  (+ 2 2)"
                            (getf (first edits) :new-text))
                   "Formatting uses synchronized server text."))
             (let* ((json (json-decode (lsp-client-format-document client file)))
                    (edits (json-array-items (json-object-get json "edits"))))
               (is (= 1 (json-object-get json "editCount")))
               (is (= 1 (length edits)))
               (is (string= "  (+ 2 2)" (json-object-get (first edits) "newText"))))
             (let ((rename-json
                     (json-decode (lsp-client-rename client file 0 8 "new-name"))))
               (is (json-object-p (json-object-get rename-json "edit")))
               (let* ((edit (json-object-get rename-json "edit"))
                      (groups (json-array-items (json-object-get edit "textEdits")))
                      (first-group (first groups))
                      (first-edit (first (json-array-items
                                          (json-object-get first-group "edits")))))
                 (is (string= "new-name" (json-object-get first-edit "newText")))
                 (is (integerp (json-object-get
                                (json-object-get (json-object-get first-edit "range")
                                                 "start")
                                "line")))))
             (let ((closed (lsp-client-did-close client file)))
               (is (null (getf closed :open))))
             (is (null (lsp-client-open-documents client)))
             (let ((rename-json (json-decode (lsp-client-rename client file 0 8 "new-name"))))
               (is (eq :null (json-object-get rename-json "edit")))))
        (lsp-client-close client)))))

(test m254-lsp-manager-edit-tools-approval-and-utf16
  (session-with-temp-dir (directory)
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory)))
           (file (m17-write-file
                  (merge-pathnames "sample.lsp" workspace)
                  "(defun old-name ()\n  (+ 1 2))\n"))
           (outside (m17-write-file
                     (merge-pathnames "outside.lsp" directory)
                     "(defun outside () 1)\n"))
           (manager (make-lsp-manager :servers (list (m254-lsp-config workspace))))
           (registry (make-tool-registry))
           (events '())
           (approvals 0)
           (executor (make-tool-executor
                      :approval-hook (lambda (request)
                                       (declare (ignore request))
                                       (incf approvals)
                                       t))))
      (unwind-protect
           (progn
             (lsp-manager-start manager :registry registry :executor executor)
             (let ((ids (tool-registry-ids registry)))
               (dolist (id '(:LSP_OPEN_DOCUMENT :LSP_CHANGE_DOCUMENT :LSP_CLOSE_DOCUMENT
                             :LSP_FORMAT :LSP_APPLY_FORMAT :LSP_RENAME :LSP_APPLY_RENAME
                             :LSP_CODE_ACTIONS :LSP_APPLY_CODE_ACTION))
                 (is (member id ids)))
               (is (= 14 (length (intersection ids
                                                (list :LSP_DEFINITION :LSP_REFERENCES
                                                      :LSP_DOCUMENT_SYMBOLS
                                                      :LSP_WORKSPACE_SYMBOLS
                                                      :LSP_DIAGNOSTICS
                                                      :LSP_OPEN_DOCUMENT :LSP_CHANGE_DOCUMENT
                                                      :LSP_CLOSE_DOCUMENT :LSP_FORMAT
                                                      :LSP_APPLY_FORMAT :LSP_RENAME
                                                      :LSP_APPLY_RENAME :LSP_CODE_ACTIONS
                                                      :LSP_APPLY_CODE_ACTION)))))))
             (let* ((format-permission (tool-executor-find-permission executor :LSP_FORMAT))
                    (apply-permission (tool-executor-find-permission executor :LSP_APPLY_FORMAT)))
               (is (eq :low (tool-permission-risk-level format-permission)))
               (is (not (tool-permission-requires-approval-p format-permission)))
               (is (eq :medium (tool-permission-risk-level apply-permission)))
               (is (tool-permission-requires-approval-p apply-permission))
               (is (not (null (tool-permission-filesystem-write-roots apply-permission)))))
             (let ((definition (tool-registry-find registry :LSP_OPEN_DOCUMENT)))
               (is (search "sample.lsp"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "open-1" :name :LSP_OPEN_DOCUMENT
                                            :arguments (list :server_id "mocklsp"
                                                             :path (namestring file)))
                            (make-tool-execution-context :definition definition)))
                   "open document returns summary"))
             (let ((definition (tool-registry-find registry :LSP_CHANGE_DOCUMENT)))
               (is (search "\"version\":1"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "change-1" :name :LSP_CHANGE_DOCUMENT
                                            :arguments (list :server_id "mocklsp"
                                                             :path (namestring file)
                                                             :text "(defun old-name ()\n  (+ 1 2)) ; changed\n"))
                            (make-tool-execution-context :definition definition)))))
             (let ((definition (tool-registry-find registry :LSP_FORMAT)))
               (is (search "  (+ 2 2)"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "fmt-1" :name :LSP_FORMAT
                                            :arguments (list :server_id "mocklsp"
                                                             :path (namestring file)))
                            (make-tool-execution-context :definition definition))))
               (signals tool-permission-denied
                 (execute-tool-call
                  executor
                  (make-tool-call :id "fmt-out" :name :LSP_FORMAT
                                  :arguments (list :server_id "mocklsp"
                                                   :path (namestring outside)))
                  (make-tool-execution-context :definition definition))))
             (let ((definition (tool-registry-find registry :LSP_APPLY_FORMAT)))
               (is (search "\"applied\":true"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "fmt-apply" :name :LSP_APPLY_FORMAT
                                            :arguments (list :server_id "mocklsp"
                                                             :path (namestring file)))
                            (make-tool-execution-context
                             :definition definition
                             :observer (lambda (event) (push event events))))))
               (is (string= "(defun old-name ()\n  (+ 2 2))\n"
                            (uiop:read-file-string file)))
               (is (> approvals 0))
               (is (find :approval-decision events
                         :key (lambda (event) (getf event :event))))
               (is (find :side-effect-intent events
                         :key (lambda (event) (getf event :event))))
               (let ((deny-executor
                       (make-tool-executor
                        :approval-policy :never
                        :handlers (list :LSP_APPLY_FORMAT
                                        (tool-executor-find executor :LSP_APPLY_FORMAT))
                        :permissions (list (tool-executor-find-permission
                                            executor :LSP_APPLY_FORMAT)))))
                 (m17-write-file file "(defun old-name ()\n  (+ 1 2))\n")
                 (signals tool-approval-denied
                   (execute-tool-call
                    deny-executor
                    (make-tool-call :id "fmt-deny" :name :LSP_APPLY_FORMAT
                                    :arguments (list :server_id "mocklsp"
                                                     :path (namestring file)))
                    (make-tool-execution-context :definition definition)))
                 (is (string= "(defun old-name ()\n  (+ 1 2))\n"
                              (uiop:read-file-string file)))))
             (m17-write-file file "(defun old-name ()\n  (+ 1 2))\n")
             (let ((definition (tool-registry-find registry :LSP_APPLY_RENAME)))
               (is (search "\"applied\":true"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "rename-1" :name :LSP_APPLY_RENAME
                                            :arguments (list :server_id "mocklsp"
                                                             :path (namestring file)
                                                             :line 0 :character 8
                                                             :new_name "new-name"))
                            (make-tool-execution-context :definition definition))))
               (is (string= "(defun new-name ()\n  (+ 1 2))\n"
                            (uiop:read-file-string file))))
             ;; Code actions: edit and command paths.
             (let ((definition (tool-registry-find registry :LSP_CODE_ACTIONS)))
               (let* ((json (json-decode
                             (execute-tool-call
                              executor
                              (make-tool-call :id "actions-1" :name :LSP_CODE_ACTIONS
                                              :arguments (list :server_id "mocklsp"
                                                               :path (namestring file)
                                                               :start_line 0 :start_character 0
                                                               :end_line 0 :end_character 1))
                              (make-tool-execution-context :definition definition))))
                      (actions (json-array-items (json-object-get json "actions"))))
                 (is (= 2 (length actions)))
                 (is (string= "Mock quickfix" (json-object-get (first actions) "title")))
                 (is (json-object-p (json-object-get (first actions) "edit")))
                 (is (string= "mock.run"
                              (json-object-get
                               (json-object-get (second actions) "command") "command")))))
             (let ((definition (tool-registry-find registry :LSP_APPLY_CODE_ACTION)))
               (m17-write-file file "(defun new-name ()\n  (+ 1 2))\n")
               (is (search "\"mode\":\"edit\""
                           (execute-tool-call
                            executor
                            (make-tool-call :id "act-apply-1" :name :LSP_APPLY_CODE_ACTION
                                            :arguments (list :server_id "mocklsp"
                                                             :path (namestring file)
                                                             :start_line 0 :start_character 0
                                                             :end_line 0 :end_character 1
                                                             :index 0))
                            (make-tool-execution-context :definition definition))))
               (is (string= "(defun new-name ()\n  (+ 5 5))\n"
                            (uiop:read-file-string file)))
               (m17-write-file file "(defun new-name ()\n  (+ 1 2))\n")
               (let ((result (execute-tool-call
                              executor
                              (make-tool-call :id "act-apply-2" :name :LSP_APPLY_CODE_ACTION
                                              :arguments (list :server_id "mocklsp"
                                                               :path (namestring file)
                                                               :start_line 0 :start_character 0
                                                               :end_line 0 :end_character 1
                                                               :index 1))
                              (make-tool-execution-context :definition definition))))
                 (is (search "\"mode\":\"command\"" result))
                 (is (search "mock.run" result))
                 (is (search "\"executed\":true" result))
                 (is (search "\"applied\":true" result)))
               (is (string= "(defun new-name ()\n  (+ 9 9))\n"
                            (uiop:read-file-string file))))
             ;; Diagnostics surfaces synchronized documents.
             (let ((diagnostics (first (lsp-manager-diagnostics manager))))
               (is (integerp (length (getf diagnostics :open-documents))))
               (is (>= (length (getf diagnostics :open-documents)) 1))))
        (lsp-manager-close manager))))

(test m254-lsp-manager-utf16-edits-capabilities-and-server-apply-edit
  (session-with-temp-dir (directory)
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace/" directory)))
           (file (m17-write-file (merge-pathnames "unicode.lsp" workspace)
                                 (format nil "~C (+ 1 2)~%" (code-char #x1F600))))
           (manager (make-lsp-manager
                     :servers (list (m254-lsp-config workspace :id "utf16lsp"
                                                     :behavior "utf16"))))
           (registry (make-tool-registry))
           (executor (make-tool-executor :approval-hook (lambda (request)
                                                         (declare (ignore request))
                                                         t))))
      (unwind-protect
           (progn
             (lsp-manager-start manager :registry registry :executor executor)
             (let ((definition (tool-registry-find registry :LSP_APPLY_FORMAT)))
               (is (search "\"editCount\":1"
                           (execute-tool-call
                            executor
                            (make-tool-call :id "utf16-apply" :name :LSP_APPLY_FORMAT
                                            :arguments (list :server_id "utf16lsp"
                                                             :path (namestring file)))
                            (make-tool-execution-context :definition definition))))
               (is (string= (format nil "~C (+ 9 9)~%" (code-char #x1F600))
                            (uiop:read-file-string file)))))
        (lsp-manager-close manager)))
    ;; Server capability checks and safe default rejection of workspace/applyEdit.
    (let* ((workspace (uiop:ensure-directory-pathname
                       (merge-pathnames "workspace2/" directory)))
           (file (m17-write-file (merge-pathnames "sample.lsp" workspace)
                                 "(defun main () 1)\n"))
           (manager (make-lsp-manager
                     :servers (list (m254-lsp-config workspace :id "nocaps"
                                                     :behavior "no_caps"))))
           (registry (make-tool-registry))
           (executor (make-tool-executor))
           (client (make-lsp-client (m254-lsp-config workspace :id "direct"))))
      (unwind-protect
           (progn
             (lsp-manager-start manager :registry registry :executor executor)
             (let ((definition (tool-registry-find registry :LSP_FORMAT)))
               (signals lsp-capability-error
                 (execute-tool-call
                  executor
                  (make-tool-call :id "nocaps-fmt" :name :LSP_FORMAT
                                  :arguments (list :server_id "nocaps"
                                                   :path (namestring file)))
                  (make-tool-execution-context :definition definition))))
             (lsp-client-initialize client)
             (lsp-client-did-open client file)
             (let ((result (json-decode
                            (lsp-client-execute-command client "mock.run" '("x")))))
               (is (json-object-get result "executed"))
               (let ((response (json-object-get result "clientResponse")))
                 (is (eq :false
                         (json-object-get
                          (json-object-get response "result") "applied" :missing))))))
        (lsp-manager-close manager)
        (lsp-client-close client)))))
