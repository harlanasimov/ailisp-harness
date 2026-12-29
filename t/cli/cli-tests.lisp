(in-package #:ailh-tests)

(in-suite :ailh-cli)

(defmacro cli-with-temp-dir ((path) &body body)
  (let ((base (gensym "BASE"))
        (raw (gensym "RAW")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-cli-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,path (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defun cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (ailh-cli:run-cli
                 arguments
                 :input (or input (make-string-input-stream ""))
                 :output output
                 :error-output error-output
                 :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun cli-write-profile (pathname plist)
  (setf plist (canonical-test-profile-plist plist))
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(test cli-help-version-usage-and-profile-validation
  (multiple-value-bind (code output error)
      (cli-run '("help"))
    (is (zerop code))
    (is (search "USAGE:" output))
    (is (not (search "--session-id" output)))
    (is (string= "" error)))
  (multiple-value-bind (code output)
      (cli-run '("version"))
    (is (zerop code))
    (is (search "ailisp-harness" output))
    (is (not (search "control protocol" output)))
    (is (search ailh-kernel:+ailisp-harness-version+ output))
    (is (search (format nil "commit ~A" ailh-kernel:+ailisp-harness-commit+)
                output))
    (is (not (search "release M" output))))
  (multiple-value-bind (code output error)
      (cli-run '("unknown-command"))
    (declare (ignore output))
    (is (= ailh-cli:+exit-usage+ code))
    (is (search "Unknown command" error)))
  (multiple-value-bind (code output error)
      (cli-run '("--wat" "help"))
    (declare (ignore output))
    (is (= ailh-cli:+exit-usage+ code))
    (is (search "Unknown CLI option" error)))
  (multiple-value-bind (code output error)
      (cli-run '("--session-id" "s1" "help"))
    (declare (ignore output))
    (is (= ailh-cli:+exit-usage+ code))
    (is (search "Unknown CLI option --session-id" error)))
  (multiple-value-bind (code output error)
      (cli-run '("--profile" "/definitely/missing/profile.sexp" "snapshot"))
    (declare (ignore output))
    (is (= ailh-cli:+exit-config+ code))
    (is (plusp (length error))))
  (cli-with-temp-dir (directory)
    (let ((profile (merge-pathnames "bad-profile.sexp" directory)))
      (cli-write-profile profile '(:id "bad" :unknown-key 1))
      (multiple-value-bind (code output error)
          (cli-run (list "--profile" (namestring profile) "snapshot"))
        (declare (ignore output))
        (is (= ailh-cli:+exit-config+ code))
        (is (search "Unknown profile key" error))))))

(test cli-profile-sessions-config-schema-diagnostics-and-serve
  (cli-with-temp-dir (directory)
    (let* ((session-dir (merge-pathnames "sessions/" directory))
           (profile (merge-pathnames "profile.sexp" directory))
           (profile-args (list "--profile" (namestring profile))))
      (cli-write-profile
       profile
       (list :id "smoke"
             :session-directory (namestring session-dir)
             :start-plugins t
             :max-turns 4))
      (multiple-value-bind (code output error)
          (cli-run (append '( "sessions" "create" "s1"
                              "--metadata" "owner=team")
                           profile-args))
        (is (zerop code) "create failed: ~A" error)
        (is (search "s1" output))
        (is (search "team" output)))
      (multiple-value-bind (code output)
          (cli-run (append '("sessions" "list") profile-args))
        (is (zerop code))
        (is (search "s1" output)))
      (multiple-value-bind (code output)
          (cli-run (append '("sessions" "query" "--metadata" "owner=team")
                           profile-args))
        (is (zerop code))
        (is (search "s1" output)))
      (multiple-value-bind (code output)
          (cli-run (append '("sessions" "query" "--metadata" "owner=other")
                           profile-args))
        (is (zerop code))
        (is (string= "" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("sessions" "resume" "s1") profile-args))
        (is (zerop code) "resume failed: ~A" error)
        (is (search "RESUMED-P" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("config" "dump") profile-args))
        (is (zerop code) "config failed: ~A" error)
        (is (search "KERNEL-ID" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("schema" "dump") profile-args))
        (is (zerop code) "schema failed: ~A" error)
        (is (plusp (length output))))
      (multiple-value-bind (code output error)
          (cli-run (append '("diagnostics") profile-args))
        (is (zerop code) "diagnostics failed: ~A" error)
        (is (search "ISSUES" output))
        (is (search "SERVICE-GRAPH" output))
        (is (search "PLUGIN-STATES" output))
        (is (search "SCOPED-CONTRIBUTIONS" output))
        (is (search "HEALTH" output)))
      (let* ((ping-line
               (ailh-control:encode-control-message
                (ailh-control:make-control-request
                 :ping :token "serve-token" :id "serve-1")))
             (input (make-string-input-stream (format nil "~A~%" ping-line))))
        (multiple-value-bind (code output error)
            (cli-run (append '("serve" "--auth-token" "serve-token") profile-args)
                     :input input)
          (is (zerop code) "serve failed: ~A" error)
          (let ((response
                  (ailh-control:decode-control-message
                   (string-trim '(#\Newline #\Return) output))))
            (is (eq t (getf response :ok)))
            (is (eq t (getf (getf response :result) :pong))))))
      (multiple-value-bind (code output error)
          (cli-run (append '("serve") profile-args))
        (declare (ignore output))
        (is (= ailh-cli:+exit-usage+ code))
        (is (search "serve requires" error)))
      (multiple-value-bind (code output error)
          (cli-run (append '("sessions" "delete" "s1") profile-args))
        (is (zerop code) "delete failed: ~A" error)
        (is (search "DELETED-P" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("sessions" "resume" "s1") profile-args))
        (declare (ignore output))
        (is (= ailh-cli:+exit-not-found+ code))
        (is (plusp (length error)))))))

(test cli-run-and-chat-headless-modes
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses '("answer one" "answer two")))
         (context (let ((context (make-context)))
                    (install-provider-registry
                     context
                     (make-provider-registry :providers (list provider)))
                    context))
         (backend (make-memory-session-backend))
         (config (make-runtime-config
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services context config)))
         (profile (make-headless-profile
                   :id "test"
                   :context context
                   :kernel (context-kernel context)
                   :session-backend backend
                   :runtime runtime
                   :provider-id :fake
                   :model "test-model"
                   :max-turns 4)))
    (multiple-value-bind (code output error)
        (cli-run '("run" "hello" "harness") :profile profile)
      (is (zerop code) "run failed: ~A" error)
      (is (string= "answer one" (string-trim '(#\Newline) output))))
    (let* ((input (make-string-input-stream (format nil "hi~%:quit~%")))
           (code 0)
           (output nil)
           (error nil))
      (multiple-value-setq (code output error)
        (cli-run '("chat") :profile profile :input input))
      (is (zerop code) "chat failed: ~A" error)
      (is (string= "answer two" (string-trim '(#\Newline) output))))
    (is (= 2 (length (session-backend-ids backend))))
    (let ((ids (session-backend-ids backend)))
      (is (every (lambda (id) (search "cli-" id)) ids)))))

(defun cli-xdg-environment (home xdg-config &rest extra)
  (append (list (cons "HOME" (namestring home))
                (cons "XDG_CONFIG_HOME" (namestring xdg-config)))
          extra))

(test cli-opt-in-xdg-default-profile-discovery
  (cli-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (xdg-config (merge-pathnames "xdg-config/" directory))
           (discovered (merge-pathnames "ailisp-harness/profile.sexp" xdg-config))
           (explicit (merge-pathnames "explicit.sexp" directory))
           (discovered-sessions (merge-pathnames "discovered-sessions/" directory))
           (explicit-sessions (merge-pathnames "explicit-sessions/" directory))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment (cli-xdg-environment home xdg-config))))
      (ensure-directories-exist discovered)
      (ensure-directories-exist home)
      (ensure-directories-exist discovered-sessions)
      (ensure-directories-exist explicit-sessions)
      (cli-write-profile
       discovered
       (list :id "discovered"
             :session-directory (namestring discovered-sessions)
             :max-turns 3))
      (cli-write-profile
       explicit
       (list :id "explicit"
             :session-directory (namestring explicit-sessions)
             :max-turns 3))
      (ailh-platform:with-runtime-adapter (adapter)
        ;; Without opt-in, a present default file does not alter no-profile CLI behavior.
        (multiple-value-bind (code output error)
            (cli-run '("sessions" "create" "memory-session"))
          (is (zerop code) "no-profile create failed: ~A" error)
          (is (search "memory-session" output)))
        (multiple-value-bind (code output error)
            (cli-run '("sessions" "list"))
          (is (zerop code) "no-profile list failed: ~A" error)
          (is (search "memory-session" output)))
        ;; Explicit --profile always wins over discovery.
        (multiple-value-bind (code output error)
            (cli-run (list "--discover-profile"
                           "--profile" (namestring explicit)
                           "sessions" "create" "explicit-session"))
          (is (zerop code) "explicit profile create failed: ~A" error)
          (is (search "explicit-session" output)))
        (multiple-value-bind (code output error)
            (cli-run (list "--discover-profile"
                           "--profile" (namestring explicit)
                           "sessions" "list"))
          (is (zerop code) "explicit profile list failed: ~A" error)
          (is (search "explicit-session" output))
          (is (not (search "flag-session" output))))
        ;; CLI flag opts into discovery.
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "create" "flag-session"))
          (is (zerop code) "discovered profile create failed: ~A" error)
          (is (search "flag-session" output)))
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "list"))
          (is (zerop code) "discovered profile list failed: ~A" error)
          (is (search "flag-session" output)))
        ;; An explicit missing --profile still fails closed, even with discovery enabled.
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile"
                       "--profile" "/definitely/missing/profile.sexp"
                       "snapshot"))
          (declare (ignore output))
          (is (= ailh-cli:+exit-config+ code))
          (is (plusp (length error))))
        ;; Environment opt-in enables discovery without the CLI flag.
        (let ((env-adapter
                (ailh-platform:make-fake-runtime-adapter
                 :environment (cli-xdg-environment
                               home xdg-config
                               (cons "AILISP_HARNESS_DISCOVER_PROFILE" "1")))))
          (ailh-platform:with-runtime-adapter (env-adapter)
            (multiple-value-bind (code output error)
                (cli-run '("sessions" "create" "env-session"))
              (is (zerop code) "env-discovered profile create failed: ~A" error)
              (is (search "env-session" output)))
            (multiple-value-bind (code output error)
                (cli-run '("sessions" "list"))
              (is (zerop code) "env-discovered profile list failed: ~A" error)
              (is (search "env-session" output)))))
        ;; An invalid discovered profile fails closed once discovery is enabled.
        (cli-write-profile discovered '(:id "bad" :unknown-key 1))
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "list"))
          (declare (ignore output))
          (is (= ailh-cli:+exit-config+ code))
          (is (search "Unknown profile key" error)))
        ;; Missing discovery target falls back to the no-profile default session directory.
        (delete-file discovered)
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "create" "fallback-session"))
          (is (zerop code) "fallback no-profile create failed: ~A" error)
          (is (search "fallback-session" output)))
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "list"))
          (is (zerop code) "fallback no-profile list failed: ~A" error)
          (is (search "fallback-session" output))
          (is (search "memory-session" output)))))))

(test cli-opt-in-legacy-home-default-profile-discovery
  (cli-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (legacy-profile (merge-pathnames ".ailisp-harness/profile.sexp" home))
           (legacy-sessions (merge-pathnames "legacy-sessions/" directory))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment (list (cons "HOME" (namestring home))))))
      (ensure-directories-exist legacy-profile)
      (ensure-directories-exist legacy-sessions)
      (cli-write-profile
       legacy-profile
       (list :id "legacy-discovered"
             :session-directory (namestring legacy-sessions)
             :max-turns 3))
      (ailh-platform:with-runtime-adapter (adapter)
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "create" "legacy-session"))
          (is (zerop code) "legacy profile create failed: ~A" error)
          (is (search "legacy-session" output)))
        (multiple-value-bind (code output error)
            (cli-run '("--discover-profile" "sessions" "list"))
          (is (zerop code) "legacy profile list failed: ~A" error)
          (is (search "legacy-session" output)))))))

(test cli-default-persistence-e2e-across-invocations
  (cli-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (xdg-config (merge-pathnames "config/" directory))
           (xdg-data (merge-pathnames "data/" directory))
           (xdg-state (merge-pathnames "state/" directory))
           (xdg-cache (merge-pathnames "cache/" directory))
           (memory-profile (merge-pathnames "memory-profile.sexp" directory))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment
                     (list (cons "HOME" (namestring home))
                           (cons "XDG_CONFIG_HOME" (namestring xdg-config))
                           (cons "XDG_DATA_HOME" (namestring xdg-data))
                           (cons "XDG_STATE_HOME" (namestring xdg-state))
                           (cons "XDG_CACHE_HOME" (namestring xdg-cache))))))
      (ensure-directories-exist home)
      (cli-write-profile memory-profile
                         '(:id "memory-demo"
                           :session-directory nil
                           :max-turns 3))
      (ailh-platform:with-runtime-adapter (adapter)
        (multiple-value-bind (code output error)
            (cli-run '("sessions" "create" "demo-session"
                       "--title" "Default Persistence"))
          (is (zerop code) "default-persistence create failed: ~A" error)
          (is (search "demo-session" output)))
        (let* ((sessions-directory
                 (merge-pathnames "ailisp-harness/sessions/" xdg-state))
               (backend (make-file-session-backend
                         :directory sessions-directory)))
          (is (uiop:directory-exists-p sessions-directory))
          (is (member "demo-session" (session-backend-ids backend)
                      :test #'string=)))
        (multiple-value-bind (code output error)
            (cli-run '("sessions" "list"))
          (is (zerop code) "default-persistence list failed: ~A" error)
          (is (search "demo-session" output))
          (is (search "Default Persistence" output)))
        (multiple-value-bind (code output error)
            (cli-run (list "--profile" (namestring memory-profile)
                           "sessions" "create" "ephemeral-session"))
          (is (zerop code) "memory-override create failed: ~A" error)
          (is (search "ephemeral-session" output)))
        (multiple-value-bind (code output error)
            (cli-run (list "--profile" (namestring memory-profile)
                           "sessions" "list"))
          (is (zerop code) "memory-override list failed: ~A" error)
          (is (string= "" output)))))))

(test cli-diagnostics-summary-and-run-startup-warnings
  (cli-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (home (merge-pathnames "home/" directory))
           (runtime nil)
           (adapter
             (make-fake-runtime-adapter
              :environment
              (list (cons "HOME" (namestring home))
                    (cons "XDG_CONFIG_HOME" (namestring (merge-pathnames "config/" home)))
                    (cons "XDG_DATA_HOME" (namestring (merge-pathnames "data/" home)))
                    (cons "XDG_STATE_HOME" (namestring (merge-pathnames "state/" home)))
                    (cons "XDG_CACHE_HOME" (namestring (merge-pathnames "cache/" home)))))))
      (ensure-directories-exist workspace)
      (ensure-directories-exist home)
      (with-runtime-adapter (adapter)
        (unwind-protect
             (let* ((context (make-context))
                    (provider (make-fake-provider :id :fake :responses '("ok")))
                    (config nil)
                    (profile nil))
               (install-provider-registry
                context (make-provider-registry :providers (list provider)))
               (let ((web-config
                       (make-web-config
                        :enabled-p t
                        :search-backend :tavily
                        :search-endpoint "https://api.tavily.com/search"
                        :search-api-key-env "AILH_TEST_MISSING_SEARCH_KEY"))
                     (mcp-servers
                       (list (list :id "bad"
                                   :transport :stdio
                                   :command "/bin/sh"
                                   :arguments '("-c" "exit 1")
                                   :timeout 1))))
                 (setf config
                       (make-runtime-config
                        :id "diagnostic-cli"
                        :workspace-root (namestring workspace)
                        :workspace-directory (namestring workspace)
                        :allow-network-p t
                        :attachment-directory nil
                        :artifact-directory nil))
                 (setf runtime
                       (make-runtime
                        :context context
                        :config config
                        :service-registry
                        (make-test-runtime-services
                         context config
                         :web-config web-config
                         :mcp-servers mcp-servers))))
               (setf profile
                     (make-headless-profile
                      :id "diagnostic-cli"
                      :context context
                      :kernel (context-kernel context)
                      :session-backend (make-memory-session-backend)
                      :runtime runtime
                      :provider-id :fake
                      :model "fake-model"
                      :max-turns 2))
               (multiple-value-bind (code output error)
                   (cli-run '("diagnostics" "summary") :profile profile)
                 (is (zerop code) "diagnostics summary failed: ~A" error)
                 (is (search "Diagnostics: degraded" output))
                 (is (search "Kernel health:" output))
                 (is (search "Service graph:" output))
                 (is (search "MCP server bad is not ready" output))
                 (is (search "Web search backend :TAVILY is not ready" output))
                 (is (search "AILH_TEST_MISSING_SEARCH_KEY" output)))
               (multiple-value-bind (code output error)
                   (cli-run '("run" "--no-stream" "hello") :profile profile)
                 (is (zerop code) "run failed: ~A" error)
                 (is (string= "ok" (string-trim '(#\Newline) output)))
                 (is (search "[diagnostic] MCP server bad is not ready" error))
                 (is (search "[diagnostic] Web search backend :TAVILY is not ready" error))
                 (is (search "diagnostics summary" error))))
          (when runtime
            (ignore-errors (runtime-close runtime))))))))

;;; bootstrap-host CLI entrypoints and inspect output

(test cli-dump-config-shows-effective-tree-and-inspect-commands
  (cli-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "inspect.sexp" directory)))
      (ensure-directories-exist workspace)
      (cli-write-profile
       profile
       (list :id "cli-inspect"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)))
      (multiple-value-bind (code output error)
          (cli-run (list "--profile" (namestring profile) "--dump-config"))
        (is (zerop code) "dump-config failed: ~A" error)
        (let* ((data (let ((*read-eval* nil))
                       (read-from-string output)))
               (tree (getf data :plugin-tree))
               (rows (getf tree :rows)))
          (is (not (null tree)))
          (is (not (null rows)))
          (is (not (null (getf tree :active-row-ids))))
          (is (some (lambda (row)
                      (eq :core/model-gateway (getf row :plugin)))
                    rows))
          (is (not (null (getf data :effective-config))))
          (is (not (null (getf data :plugin-composition))))
          (is (equal (getf data :plugin-composition)
                     (getf (getf data :effective-config)
                           :plugin-composition)))
          (is (equal (getf tree :rows)
                     (getf (getf (getf data :effective-config) :plugin-tree)
                           :rows)))))
      (dolist (entry '(("plugin-tree" "SERVICE-BINDINGS")
                       ("plugin-composition" "SCHEMA-VERSION")
                       ("service-providers" "PLUGIN-ID")
                       ("waiting-reasons" nil)
                       ("effective-config" "PLUGIN-TREE")
                       ("health" "KERNEL-HEALTH")))
        (multiple-value-bind (code output error)
            (cli-run (list "--profile" (namestring profile)
                           "inspect" (first entry)))
          (is (zerop code) "inspect ~A failed: ~A" (first entry) error)
          (is (plusp (length output)))
          (when (second entry)
            (is (search (second entry) output)
                "inspect ~A output missing ~A"
                (first entry) (second entry))))))))

(test cli-run-chat-and-serve-entrypoints-use-bootstrap-host
  (cli-with-temp-dir (workspace)
    (let* ((provider (make-fake-provider
                      :id :fake
                      :responses '("answer one" "answer two")))
           (profile (m21-make-profile provider :workspace-root workspace))
           (host (headless-profile-bootstrap-host profile)))
      (unwind-protect
           (progn
             (multiple-value-bind (code output error)
                 (m21-cli-run '("run" "hello") :profile profile)
               (is (zerop code) "run failed: ~A" error)
               (is (search "answer one" output))
               (is (member :headless
                           (ailh-boot:bootstrap-host-mode-history host))))
             (let ((input (make-string-input-stream
                           (format nil "hello~%:quit~%"))))
               (multiple-value-bind (code output error)
                   (m21-cli-run '("chat") :profile profile :input input)
                 (is (zerop code) "chat failed: ~A" error)
                 (is (search "answer two" output))
                 (is (member :headless
                             (ailh-boot:bootstrap-host-mode-history host)))))
             (let* ((ping
                      (ailh-control:encode-control-message
                       (ailh-control:make-control-request
                        :ping :token "serve-token" :id "ping")))
                    (input (make-string-input-stream (format nil "~A~%" ping))))
               (multiple-value-bind (code output error)
                   (m21-cli-run '("serve" "--auth-token" "serve-token")
                                :profile profile
                                :input input)
                 (is (zerop code) "serve control failed: ~A" error)
                 (is (search "PONG" output))
                 (is (member :control
                             (ailh-boot:bootstrap-host-mode-history host)))))
             (multiple-value-bind (code output error)
                 (m21-cli-run '("serve" "acp")
                              :profile profile
                              :input (make-string-input-stream ""))
               (declare (ignore output))
               (is (zerop code) "serve acp failed: ~A" error)
               (is (member :acp
                           (ailh-boot:bootstrap-host-mode-history host)))))
        (ignore-errors (runtime-close (headless-profile-runtime profile)))
        (ignore-errors (ailh-boot:bootstrap-shutdown host))))))

;;; Internal-prototype profiles reject legacy fields

(test cli-rejects-legacy-profile-fields
  (cli-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "legacy.sexp" directory)))
      (ensure-directories-exist workspace)
      (cli-write-profile
       profile
       (list :id "legacy-cli"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)
             :session-directory nil
             :bundles '(:builtin-tools)
             :context '(:context-window 4096
                        :output-reserve 1024
                        :pressure-threshold 0.75
                        :critical-threshold 0.9)))
      (multiple-value-bind (code output error)
          (cli-run (list "--profile" (namestring profile)
                         "diagnostics" "summary"))
        (declare (ignore output))
        (is (= ailh-cli:+exit-config+ code))
        (is (search "Unknown profile key" error))))))

(test cli-sexp-output-is-pretty-printed
  (multiple-value-bind (code output error)
      (cli-run '("errors"))
    (is (zerop code) "errors failed: ~A" error)
    (is (string= "" error))
    (is (search "(:CODE :INVALID-REQUEST" output))
    (is (> (count #\Newline output) 1)
        "expected pretty-printed multi-line S-expression output")
    (let ((*read-eval* nil))
      (is (listp (read-from-string output))))))

(test cli-clingon-option-parsing-and-subcommand-guards
  (cli-with-temp-dir (directory)
    (let* ((session-dir (merge-pathnames "sessions/" directory))
           (profile (merge-pathnames "profile.sexp" directory))
           (profile-file (namestring profile)))
      (cli-write-profile
       profile
       (list :id "clingon-parse"
             :session-directory (namestring session-dir)
             :start-plugins t
             :max-turns 3))
      ;; Long options accept --key=value and repeatable values merge across
      ;; parent command and subcommand parsing levels.
      (multiple-value-bind (code output error)
          (cli-run (list (format nil "--profile=~A" profile-file)
                         "--metadata" "owner=team"
                         "sessions" "create" "split-options"
                         "--metadata" "stage=review"
                         "--title" "Split Options"))
        (is (zerop code) "split-option create failed: ~A" error)
        (is (search "team" output))
        (is (search "review" output))
        (is (search "Split Options" output)))
      (multiple-value-bind (code output error)
          (cli-run (list "--profile" profile-file
                         "sessions" "create" "repeated-options"
                         "--metadata" "alpha=one"
                         "--metadata" "beta=two"))
        (is (zerop code) "repeated-option create failed: ~A" error)
        (is (search "one" output))
        (is (search "two" output)))
      ;; Near-miss subcommands produce the existing deterministic usage error.
      (multiple-value-bind (code output error)
          (cli-run (list "--profile" profile-file "sessions" "lis"))
        (declare (ignore output))
        (is (= ailh-cli:+exit-usage+ code))
        (is (search "Unknown sessions subcommand lis" error))))))
