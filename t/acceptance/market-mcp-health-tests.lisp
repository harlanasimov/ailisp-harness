(in-package #:ailh-tests)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(in-suite :ailh-market-mcp)

(defun mh-script ()
  (namestring (merge-pathnames "scripts/check-market-mcp.sh" (pa-repo-root))))

(defun mh-run-script (arguments)
  (sb-ext:with-timeout 120
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (mh-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defun mh-call-with-env (environment thunk)
  (let ((saved
          (mapcar (lambda (entry)
                    (let ((name (string-upcase (string (first entry)))))
                      (cons name (sb-ext:posix-getenv name))))
                  environment)))
    (unwind-protect
         (progn
           (dolist (entry environment)
             (let ((name (string-upcase (string (first entry))))
                   (value (second entry)))
               (if value
                   (sb-posix:setenv name value 1)
                   (sb-posix:unsetenv name))))
           (funcall thunk))
      (dolist (entry saved)
        (if (cdr entry)
            (sb-posix:setenv (car entry) (cdr entry) 1)
            (sb-posix:unsetenv (car entry)))))))

(defun mh-write-profile (path directory mcp-servers &key (approval-policy :never))
  (let ((workspace (merge-pathnames "workspace/" directory))
        (sessions (merge-pathnames "sessions/" directory)))
    (ensure-directories-exist workspace)
    (ensure-directories-exist sessions)
    (mh-write-plugin-mcp-profile path directory mcp-servers
                                 :id "market-mcp-health-test"
                                 :approval-policy approval-policy)))

(defun mh-write-plugin-mcp-profile (path directory mcp-servers
                                          &key (id "market-mcp-plugin-row-test")
                                               (approval-policy :never))
  (let ((workspace (merge-pathnames "workspace/" directory))
        (sessions (merge-pathnames "sessions/" directory)))
    (ensure-directories-exist workspace)
    (ensure-directories-exist sessions)
    (pa-write-profile
     path
     (append
      (list :id id
            :configuration
            (list :workspace-root (namestring workspace)
                  :workspace-directory (namestring workspace)
                  :session-directory (namestring sessions)
                  :sandbox-mode :workspace-write
                  :approval-policy approval-policy
                  :allow-network-p nil
                  :start-plugins t)
            :bundles '(:core-base))
      (when mcp-servers
        (list :plugins
              (list (list :id :core/mcp
                          :plugin :core/mcp
                          :config
                          (list :start-p t
                                :servers mcp-servers)))))))))

(defun mh-example-mcp-servers (plist)
  (let* ((row (find :core/mcp (getf plist :plugins)
                    :key (lambda (candidate) (getf candidate :plugin))
                    :test #'eq)))
    (getf (getf row :config) :servers)))

(defun mh-mock-mcp-config (&key (id "market-data")
                                (allow-tools '("market_quote"))
                                (deny-tools '("market_news" "write"))
                                (toolset "quant")
                                (loading-policy :eager))
  (list :id id
        :transport :stdio
        :command (pa-sbcl-command)
        :arguments (list "--script" (pa-mock-script))
        :environment (append (pa-integration-environment :mode "mcp")
                             (list (cons :mock_toolset toolset)))
        :working-directory (namestring (pa-repo-root))
        :timeout 10
        :allow-tools allow-tools
        :deny-tools deny-tools
        :tool-loading-policy loading-policy
        :auto-approve-read-only-p t
        :require-approval-for-writes-p t))

(test market-mcp-health-script-usage-and-validation
  (multiple-value-bind (code output error-output)
      (mh-run-script (list "--help"))
    (is (= 0 code))
    (is (search "check-market-mcp.sh" output))
    (is (search "never calls an LLM provider" output))
    (is (search "--call-tool" output))
    (is (search "never put API keys" output))
    (is (search "market-data-mcp-wrapper.sh.example" output))
    (is (string= "" error-output)))
  (multiple-value-bind (code output error-output)
      (mh-run-script nil)
    (declare (ignore output))
    (is (= 2 code))
    (is (search "--profile FILE" error-output)))
  (multiple-value-bind (code output error-output)
      (mh-run-script (list "--bogus"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "unknown argument" error-output)))
  (multiple-value-bind (code output error-output)
      (mh-run-script (list "--profile"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "--profile requires a file" error-output)))
  (pa-with-temp-dir (directory)
    (let ((profile (merge-pathnames "profile.sexp" directory)))
      (mh-write-profile profile directory nil)
      (multiple-value-bind (code output error-output)
          (mh-run-script (list "--profile" (namestring profile)))
        (declare (ignore output))
        (is (= 1 code))
        (is (search "does not configure any active :core/mcp plugin row :servers" error-output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script (list "--profile" (namestring profile)
                               "--arguments" "{\"symbol\":\"AAPL\"}"))
        (declare (ignore output))
        (is (= 2 code))
        (is (search "--arguments requires --call-tool" error-output)))))
  (multiple-value-bind (code output error-output)
      (mh-run-script (list "--profile" "/nonexistent/market-mcp-profile.sexp"))
    (declare (ignore output))
    (is (= 1 code))
    (is (search "profile not found" error-output))))

(test market-mcp-health-ready-filtered-tools-and-guarded-call
  (pa-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "profile.sexp" directory))
           (config (mh-mock-mcp-config)))
      (mh-write-profile profile directory (list config))
      (multiple-value-bind (code output error-output)
          (mh-run-script (list "--profile" (namestring profile)))
        (is (= 0 code) "health failed: ~A" error-output)
        (is (search "MCP_CONFIGURED=1" output))
        (is (search "MCP_CONFIGURED_IDS=market-data" output))
        (is (search "MCP_SELECTED=1" output))
        (is (search "MCP_SERVER_ID=market-data" output))
        (is (search "MCP_TRANSPORT=STDIO" output))
        (is (search "MCP_LOADING_POLICY=EAGER" output))
        (is (search "MCP_STATUS=ready" output))
        (is (search "MCP_READY=true" output))
        (is (search "MCP_PROTOCOL_VERSION=" output))
        (is (search "MCP_DISCOVERED_TOOLS=MARKET_QUOTE,MARKET_NEWS" output))
        (is (search "MCP_FILTERED_TOOLS=MARKET_NEWS" output))
        (is (search "MCP__MARKET-DATA__MARKET_QUOTE" output))
        (is (not (search "MCP__MARKET-DATA__MARKET_NEWS" output)))
        (is (search "MCP_LAST_ERROR=" output))
        (is (search "MARKET_MCP_HEALTH_OK=true" output))
        (is (string= "" error-output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile)
                 "--server" "market-data"
                 "--call-tool" "market_quote"
                 "--arguments" "{\"symbol\":\"AAPL\"}"))
        (is (= 0 code) "tool probe failed: ~A" error-output)
        (is (search "NOTE: executing one MCP tool" error-output))
        (is (search "TOOL_CALL_ID=MCP__MARKET-DATA__MARKET_QUOTE" output))
        (is (search "TOOL_CALL_OK=true" output))
        (is (search "TOOL_RESULT_PREVIEW=quote: symbol=AAPL price=180.50" output))
        (is (search "MARKET_MCP_HEALTH_OK=true" output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile)
                 "--call-tool" "MCP__MARKET-DATA__MARKET_QUOTE"
                 "--arguments" "{\"symbol\":\"MSFT\"}"))
        (is (= 0 code) "full tool id probe failed: ~A" error-output)
        (is (search "TOOL_CALL_OK=true" output))
        (is (search "symbol=MSFT" output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile)
                 "--server" "market-data"
                 "--call-tool" "market_news"
                 "--arguments" "{\"symbol\":\"AAPL\"}"))
        (declare (ignore error-output))
        (is (= 1 code))
        (is (search "TOOL_CALL_OK=false" output))
        (is (search "not registered after allow/deny filtering" output))
        (is (search "MARKET_MCP_HEALTH_OK=false" output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile)
                 "--server" "market-data"
                 "--call-tool" "market_quote"
                 "--arguments" "not-json"))
        (declare (ignore error-output))
        (is (= 1 code))
        (is (search "TOOL_CALL_OK=false" output))
        (is (search "Invalid --arguments JSON" output))
        (is (search "MARKET_MCP_HEALTH_OK=false" output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile)
                 "--server" "market-data"
                 "--call-tool" "market_quote"
                 "--arguments" "[]"))
        (declare (ignore error-output))
        (is (= 1 code))
        (is (search "--arguments must be a JSON object" output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile) "--server" "nope"))
        (declare (ignore output))
        (is (= 1 code))
        (is (search "not configured in profile" error-output))
        (is (search "market-data" error-output)))
      (mh-call-with-env
       (list (list "AILISP_HARNESS_MARKET_MCP_PROFILE" (namestring profile))
             (list "AILISP_HARNESS_MARKET_MCP_SERVER" nil)
             (list "AILISP_HARNESS_MARKET_MCP_TOOL" nil))
       (lambda ()
         (multiple-value-bind (code output error-output)
             (mh-run-script nil)
           (declare (ignore error-output))
           (is (= 0 code))
           (is (search "MARKET_MCP_HEALTH_OK=true" output))))))))

(test market-mcp-health-degraded-server
  (pa-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "profile.sexp" directory))
           (broken
             (list :id "broken-market"
                   :transport :stdio
                   :command "/usr/bin/false"
                   :arguments nil
                   :environment (list (cons :lang "C"))
                   :working-directory (namestring directory)
                   :timeout 2
                   :allow-tools '("quote")
                   :tool-loading-policy :eager
                   :auto-approve-read-only-p t
                   :require-approval-for-writes-p t)))
      (mh-write-profile profile directory (list broken))
      (multiple-value-bind (code output error-output)
          (mh-run-script (list "--profile" (namestring profile)))
        (declare (ignore error-output))
        (is (= 1 code))
        (is (search "MCP_SERVER_ID=broken-market" output))
        (is (search "MCP_STATUS=error" output))
        (is (search "MCP_READY=false" output))
        (is (search "MCP_LAST_ERROR=" output))
        (is (not (search "MCP_LAST_ERROR=\n" output)))
        (is (search "MARKET_MCP_HEALTH_OK=false" output))))
    (let* ((profile (merge-pathnames "missing-command.sexp" directory))
           (broken
             (list :id "missing-command"
                   :transport :stdio
                   :command "/nonexistent/ailisp-harness-market-mcp"
                   :arguments nil
                   :environment (list (cons :lang "C"))
                   :working-directory (namestring directory)
                   :timeout 2
                   :allow-tools '("quote")
                   :tool-loading-policy :eager
                   :auto-approve-read-only-p t
                   :require-approval-for-writes-p t)))
      (mh-write-profile profile directory (list broken))
      (multiple-value-bind (code output error-output)
          (mh-run-script (list "--profile" (namestring profile)))
        (declare (ignore output))
        (is (= 1 code))
        (is (search "does not exist or is not a regular file" error-output))))))

(test market-mcp-example-profile-and-wrapper
  (let* ((template (merge-pathnames "examples/profiles/market-mcp.sexp.example" (pa-repo-root)))
         (plist (read-safe-profile-file template))
         (config (getf plist :configuration))
         (servers (mh-example-mcp-servers plist))
         (text (pa-read-text template)))
    (validate-profile-plist plist :allow-control-keys nil :source (namestring template))
    (is (null (getf config :mcp-servers)))
    (is (eq t (getf config :start-plugins)))
    (is (member :core-base (getf plist :bundles)))
    (is (= 1 (length servers)))
    (let ((server (first servers)))
      (is (string= "market-data" (getf server :id)))
      (is (search "market-data-mcp-wrapper.sh" (getf server :command)))
      (is (member "quote" (getf server :allow-tools) :test #'string=))
      (is (member "order" (getf server :deny-tools) :test #'string=))
      (is (eq :eager (getf server :tool-loading-policy)))
      (is (eq t (getf server :auto-approve-read-only-p))))
    (is (search "/path/to/market-data-mcp-wrapper.sh" text))
    (is (not (search "sk-" text)))
    (is (not (null
              (profile-composition-plugin-tree
               (compose-profile :profile-path template
                                :base-directory (pa-repo-root)))))))
  (let* ((wrapper-template
           (merge-pathnames
            "examples/market-data-mcp/market-data-mcp-wrapper.sh.example"
            (pa-repo-root)))
         (wrapper-text (pa-read-text wrapper-template)))
    (is (search "AILISP_HARNESS_MARKET_MCP_COMMAND" wrapper-text))
    (is (search "MARKET_DATA_API_KEY" wrapper-text))
    (is (search "security find-generic-password" wrapper-text))
    (is (search "exec \"$AILISP_HARNESS_MARKET_MCP_COMMAND\" \"$@\"" wrapper-text))
    (is (not (search "sk-" wrapper-text)))
    (pa-with-temp-dir (directory)
      (let ((wrapper (merge-pathnames "wrapper.sh" directory)))
        (pa-write-text wrapper wrapper-text)
        (multiple-value-bind (output error-output code)
            (uiop:run-program (list "bash" "-n" (namestring wrapper))
                              :output :string
                              :error-output :string
                              :ignore-error-status t)
          (is (= 0 code) "wrapper syntax failed: ~A~A" output error-output))
        (mh-call-with-env
         (list (list "AILISP_HARNESS_MARKET_MCP_COMMAND" nil)
               (list "AILISP_HARNESS_MARKET_DISABLE_KEYCHAIN" "1")
               (list "MARKET_DATA_API_KEY" nil))
         (lambda ()
           (multiple-value-bind (output error-output code)
               (uiop:run-program (list "bash" (namestring wrapper) "--stdio")
                                 :output :string
                                 :error-output :string
                                 :ignore-error-status t)
             (declare (ignore output))
             (is (not (= 0 code)))
             (is (search "Set AILISP_HARNESS_MARKET_MCP_COMMAND" error-output)))))
        (mh-call-with-env
         (list (list "AILISP_HARNESS_MARKET_MCP_COMMAND" "/bin/echo")
               (list "AILISP_HARNESS_MARKET_DISABLE_KEYCHAIN" "1")
               (list "MARKET_DATA_API_KEY" nil))
         (lambda ()
           (multiple-value-bind (output error-output code)
               (uiop:run-program
                (list "bash" (namestring wrapper) "--stdio" "--probe")
                :output :string
                :error-output :string
                :ignore-error-status t)
             (is (= 0 code) "wrapper exec failed: ~A" error-output)
             (is (search "--stdio --probe" output)))))))))


(test market-mcp-health-plugin-row-profile
  (pa-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "plugin-row-profile.sexp" directory))
           (config (mh-mock-mcp-config)))
      (mh-write-plugin-mcp-profile profile directory (list config))
      (multiple-value-bind (code output error-output)
          (mh-run-script (list "--profile" (namestring profile)))
        (is (= 0 code) "plugin-row health failed: ~A" error-output)
        (is (search "MCP_CONFIGURED=1" output))
        (is (search "MCP_CONFIGURED_IDS=market-data" output))
        (is (search "MCP_SERVER_ID=market-data" output))
        (is (search "MCP_STATUS=ready" output))
        (is (search "MCP_TOOLS=MCP__MARKET-DATA__MARKET_QUOTE" output)))
      (multiple-value-bind (code output error-output)
          (mh-run-script
           (list "--profile" (namestring profile)
                 "--server" "market-data"
                 "--call-tool" "market_quote"
                 "--arguments" "{\"symbol\":\"AAPL\"}"))
        (is (= 0 code) "plugin-row tool probe failed: ~A" error-output)
        (is (search "TOOL_CALL_OK=true" output))
        (is (search "quote: symbol=AAPL price=180.50" output))))))
