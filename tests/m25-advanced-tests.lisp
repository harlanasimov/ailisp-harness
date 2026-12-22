(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.execution.adapters.m25)

(defun m253-make-runtime (context workspace
                          &key terminal run-code worktrees
                            browser-adapter computer-use-adapter
                            (sandbox-mode :workspace-write)
                            (approval-policy :ask)
                            (allow-network-p t)
                            (approval-hook (make-instance '<allow-all-approver>))
                            (additional-roots '())
                            spill-context)
  (let* ((profile
           (append
            (list :id "m253"
                  :workspace-root (namestring workspace)
                  :workspace-directory (namestring workspace)
                  :additional-roots (mapcar #'namestring additional-roots)
                  :sandbox-mode sandbox-mode
                  :approval-policy approval-policy
                  :allow-network-p allow-network-p
                  :mcp-servers '()
                  :lsp-servers '())
            (when terminal (list :terminal terminal))
            (when run-code (list :run-code run-code))
            (when worktrees (list :worktrees worktrees))
            (when spill-context (list :context spill-context))))
         (config (runtime-config-from-profile-plist
                  profile :base-directory workspace :id "m253")))
    (make-runtime :context context
                  :config config
                  :start-managers nil
                  :approval-hook approval-hook
                  :browser-adapter browser-adapter
                  :computer-use-adapter computer-use-adapter)))

(defun m253-json (text)
  (json-decode text))

(defun m253-get (object key)
  (json-object-get object key))

(defun m253-true-p (value)
  (or (eq value :true) (eq value t)))

(defun m253-json-get (object key)
  (json-object-get object key))

(defun m253-json-list-get (object key)
  (json-array-items (json-object-get object key)))

(defun m253-find-git ()
  (or (find-executable "git")
      (let ((probe (probe-file "/usr/bin/git")))
        (and probe (truename probe)))))

(defun m253-git (workspace &rest arguments)
  (let ((git (m253-find-git)))
    (unless git
      (error "git executable is required for M25.3 worktree tests"))
    (uiop:run-program (append (list (namestring git) "-C" (namestring workspace))
                              arguments)
                      :force-shell nil :output :string :error-output :string
                      :ignore-error-status t)))

(defun m253-init-git-workspace (workspace)
  (ensure-directories-exist workspace)
  (m253-git workspace "init" "-q")
  (m20-write-file (merge-pathnames "initial.txt" workspace) (format nil "initial~%"))
  (m253-git workspace "add" "initial.txt")
  (m253-git workspace "-c" "user.name=M25 Test" "-c" "user.email=m25@example.test"
            "commit" "-q" "-m" "initial")
  workspace)

;;; Configuration, schema, and runtime wiring

(test m253-execution-config-schema-and-runtime-wiring
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (browser (make-function-browser-adapter
                     :name :wire-browser
                     :functions (list :open (lambda (args)
                                              (declare (ignore args))
                                              "wire-session"))))
           (computer (make-function-computer-use-adapter
                      :name :wire-computer
                      :functions (list :screenshot (lambda (args)
                                                     (declare (ignore args))
                                                     "wire-screen"))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (let ((terminal-default (make-terminal-config))
            (run-code-default (make-run-code-config))
            (worktree-default (make-worktree-config)))
        (is (terminal-config-enabled-p terminal-default))
        (is (= 4 (terminal-config-max-sessions terminal-default)))
        (is (eq :auto (terminal-config-default-mode terminal-default)))
        (is (run-code-config-enabled-p run-code-default))
        (is (eq :shell (run-code-config-default-language run-code-default)))
        (is (not (null (run-code-config-language run-code-default :shell))))
        (is (worktree-config-enabled-p worktree-default))
        (is (string= ".lisp-harness/worktrees"
                     (worktree-config-directory worktree-default)))
        (signals invalid-execution-config
          (make-terminal-config :max-sessions 0))
        (signals invalid-execution-config
          (make-terminal-config :default-mode :bogus))
        (signals invalid-execution-config
          (make-run-code-config :default-language :missing))
        (signals invalid-execution-config
          (make-run-code-config
           :languages (list (list :name :broken :executable "/missing/bin"
                                  :arguments (list "{script}") :extension "sh"))))
        (signals invalid-execution-config
          (make-worktree-config :directory "../outside"))
        (signals invalid-execution-config
          (make-worktree-config :directory "/absolute/worktrees")))
      (unwind-protect
           (let* ((runtime
                    (setf runtime
                          (m253-make-runtime
                           context workspace
                           :terminal '(:max-sessions 2 :max-buffer-bytes 4096
                                       :max-output-bytes 1024 :default-mode :pipe)
                           :run-code '(:enabled t :timeout 5 :max-output-bytes 2048
                                       :default-language :shell)
                           :worktrees '(:directory ".worktrees" :max-worktrees 3)
                           :browser-adapter browser
                           :computer-use-adapter computer)))
                  (config (runtime-config runtime))
                  (effective (runtime-effective-config runtime))
                  (diagnostics (runtime-diagnostics runtime))
                  (schema (runtime-config-schema)))
             (is (typep (runtime-execution runtime) '<advanced-execution>))
             (is (= 2 (terminal-config-max-sessions (runtime-config-terminal config))))
             (is (= 5 (run-code-config-timeout (runtime-config-run-code config))))
             (is (string= ".worktrees"
                          (worktree-config-directory (runtime-config-worktrees config))))
             (is (not (null (getf effective :execution))))
             (is (equal :wire-browser
                        (getf (getf (getf effective :execution) :browser) :name)))
             (is (getf (getf (getf effective :execution) :browser) :available-p))
             (is (equal :wire-computer
                        (getf (getf (getf effective :execution) :computer) :name)))
             (is (not (null (getf diagnostics :execution))))
             (is (find :terminal (getf schema :top-level)
                       :key (lambda (entry) (getf entry :key))))
             (is (find :max-sessions (getf schema :terminal)
                       :key (lambda (entry) (getf entry :key))))
             (is (find :languages (getf schema :run-code)
                       :key (lambda (entry) (getf entry :key))))
             (is (find :directory (getf schema :worktrees)
                       :key (lambda (entry) (getf entry :key))))
             (dolist (tool-id '(:terminal_open :terminal_send :terminal_read
                                :terminal_close :terminal_list :run_code
                                :browser :computer :worktree_create
                                :worktree_enter :worktree_exit :worktree_list
                                :worktree_remove))
               (is (member tool-id (tool-registry-ids
                                    (runtime-tool-registry runtime))))
               (is (not (null (tool-executor-find (runtime-tool-executor runtime)
                                                 tool-id)))))
             (let ((terminal-perm (tool-executor-find-permission
                                   (runtime-tool-executor runtime) :terminal_open))
                   (run-code-perm (tool-executor-find-permission
                                   (runtime-tool-executor runtime) :run_code))
                   (browser-perm (tool-executor-find-permission
                                  (runtime-tool-executor runtime) :browser))
                   (computer-perm (tool-executor-find-permission
                                   (runtime-tool-executor runtime) :computer))
                   (worktree-perm (tool-executor-find-permission
                                   (runtime-tool-executor runtime) :worktree_create)))
               (is (eq :high (tool-permission-risk-level terminal-perm)))
               (is (tool-permission-requires-approval-p terminal-perm))
               (is (eq :high (tool-permission-risk-level run-code-perm)))
               (is (tool-permission-requires-approval-p run-code-perm))
               (is (eq :high (tool-permission-risk-level browser-perm)))
               (is (tool-permission-requires-approval-p browser-perm))
               (is (eq :high (tool-permission-risk-level computer-perm)))
               (is (tool-permission-requires-approval-p computer-perm))
               (is (eq :high (tool-permission-risk-level worktree-perm)))
               (is (tool-permission-requires-approval-p worktree-perm))))
        (ignore-errors (runtime-close runtime)))
      (flet ((invalid-profile (plist)
               (signals invalid-runtime-config
                 (runtime-config-from-profile-plist
                  (append (list :workspace-root (namestring workspace)
                                :workspace-directory (namestring workspace))
                          plist)
                  :base-directory directory))))
        (invalid-profile (list :terminal '(:max-sessions 0)))
        (invalid-profile (list :terminal '(:unknown 1)))
        (invalid-profile (list :run-code '(:languages
                                            ((:name :bad :executable "/missing"
                                                     :arguments ("{script}")
                                                     :extension "sh")))))
        (invalid-profile (list :worktrees '(:directory "../escape")))))))

;;; Persistent terminal / PTY

(test m253-terminal-persistent-state-bounds-and-policy
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist (merge-pathnames "sub/" workspace))
      (unwind-protect
           (let ((runtime
                   (setf runtime
                         (m253-make-runtime
                          context workspace
                          :terminal '(:max-sessions 1 :max-buffer-bytes 4096
                                      :max-output-bytes 512 :default-mode :pipe))))
                 (events '()))
             (let* ((opened (m253-json
                             (m20-call runtime context :terminal_open
                                       '(:mode "pipe")
                                       :observer
                                       (lambda (event) (push event events)))))
                    (session-id (m253-get opened "session_id")))
               (let ((event-types (mapcar (lambda (event) (getf event :event))
                                          events)))
                 (is (member :permission event-types))
                 (is (member :sandbox event-types))
                 (is (member :approval-request event-types))
                 (is (member :side-effect-intent event-types)))
               (is (stringp session-id))
               (is (equal "pipe" (m253-get opened "mode")))
               (is (m253-true-p (m253-get opened "alive_p")))
               (m20-call runtime context :terminal_send
                         (list :session-id session-id :input "cd sub" :wait-ms 150))
               (let* ((sent (m253-json
                             (m20-call runtime context :terminal_send
                                       (list :session-id session-id
                                             :input "pwd; printf 'M253-TERM'"
                                             :wait-ms 300))))
                      (output (m253-get sent "output")))
                 (is (search "/sub" output))
                 (is (search "M253-TERM" output)))
               (m20-call runtime context :terminal_send
                         (list :session-id session-id
                               :input "printf 'state' > terminal-state.txt"
                               :wait-ms 200))
               (is (probe-file (merge-pathnames "sub/terminal-state.txt" workspace)))
               (signals tool-outcome-unknown
                 (m20-call runtime context :terminal_open '(:mode "pipe")))
               (let* ((listed (m253-json (m20-call runtime context :terminal_list nil)))
                      (sessions (m253-json-list-get listed "sessions")))
                 (is (= 1 (length sessions)))
                 (is (equal session-id (m253-get (first sessions) "session_id"))))
               (let* ((big (make-string 2000 :initial-element #\b))
                      (sent (m253-json
                             (m20-call runtime context :terminal_send
                                       (list :session-id session-id
                                             :input (format nil "printf '~A'" big)
                                             :wait-ms 300))))
                      (output (m253-get sent "output")))
                 (is (m253-true-p (m253-get sent "output_truncated_p")))
                 (is (<= (length output) 512)))
               (m20-call runtime context :terminal_read
                         (list :session-id session-id :wait-ms 0))
               (let ((closed (m253-json
                              (m20-call runtime context :terminal_close
                                        (list :session-id session-id)))))
                 (is (m253-true-p (m253-get closed "closed_p"))))
               (signals tool-outcome-unknown
                 (m20-call runtime context :terminal_close
                           (list :session-id session-id)))
               (signals tool-outcome-unknown
                 (m20-call runtime context :terminal_send
                           (list :session-id "missing" :input "x")))
               (when (terminal-pty-supported-p)
                 (let* ((pty (m253-json (m20-call runtime context :terminal_open
                                                  '(:mode "pty"))))
                        (pty-id (m253-get pty "session_id")))
                   (is (equal "pty" (m253-get pty "mode")))
                   (let* ((sent (m253-json
                                 (m20-call runtime context :terminal_send
                                           (list :session-id pty-id
                                                 :input "echo PTY-M253-$((1+1))"
                                                 :wait-ms 400))))
                          (output (m253-get sent "output")))
                     (is (search "PTY-M253-2" output)))
                   (m20-call runtime context :terminal_close
                             (list :session-id pty-id))))))
        (ignore-errors (and runtime (runtime-close runtime))))
      (let ((disabled-context (make-context))
            (disabled-runtime nil)
            (denied-context (make-context))
            (denied-runtime nil))
        (unwind-protect
             (progn
               (setf disabled-runtime
                     (m253-make-runtime disabled-context workspace
                                        :terminal '(:enabled nil)))
               (signals tool-outcome-unknown
                 (m20-call disabled-runtime disabled-context :terminal_open
                           '(:mode "pipe")))
               (setf denied-runtime
                     (m253-make-runtime denied-context workspace
                                        :approval-hook
                                        (make-instance '<deny-all-approver>)))
               (signals tool-approval-denied
                 (m20-call denied-runtime denied-context :terminal_open
                           '(:mode "pipe"))))
          (ignore-errors (and disabled-runtime (runtime-close disabled-runtime)))
          (ignore-errors (and denied-runtime (runtime-close denied-runtime))))))))

;;; Sandboxed run_code

(test m253-run-code-sandboxed-languages-bounds-and-approval
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist (merge-pathnames "sub/" workspace))
      (m20-write-file (merge-pathnames "sub/data.txt" workspace) "sub-data")
      (unwind-protect
           (let ((runtime (setf runtime (m253-make-runtime context workspace))))
             (let ((output (m20-call runtime context :run_code
                                     '(:language "shell"
                                       :code "printf 'hello-code'"))))
               (is (search "language: shell" output))
               (is (search "exit_code: 0" output))
               (is (search "hello-code" output)))
             (let ((output (m20-call runtime context :run_code
                                     '(:language "shell"
                                       :code "pwd; cat data.txt"
                                       :working-directory "sub"))))
               (is (search "/sub" output))
               (is (search "sub-data" output)))
             (let ((output (m20-call runtime context :run_code
                                     '(:language "shell"
                                       :code "printf '%s' \"$1\""
                                       :arguments ("ARG-M253")))))
               (is (search "ARG-M253" output)))
             (let ((output (m20-call runtime context :run_code
                                     '(:language "shell"
                                       :code "echo oops >&2; exit 3"))))
               (is (search "exit_code: 3" output))
               (is (search "oops" output)))
             (is (null (uiop:directory-files
                        workspace ".lisp-harness-run-code-*")))
             (signals tool-outcome-unknown
               (m20-call runtime context :run_code
                         '(:language "missing" :code "x")))
             (let ((config (advanced-execution-run-code-config
                            (runtime-execution runtime))))
               (when (run-code-config-language config :lisp)
                 (let ((output (m20-call runtime context :run_code
                                         '(:language "lisp"
                                           :code "(format t \"LISP-M253-~D\" (+ 40 2))"))))
                   (is (search "LISP-M253-42" output))))))
        (ignore-errors (and runtime (runtime-close runtime))))
      ;; Custom language, source/timeout limits, disabled flag, sandbox.
      (let ((custom-context (make-context))
            (custom-runtime nil))
        (unwind-protect
             (progn
               (setf custom-runtime
                     (m253-make-runtime
                      custom-context workspace
                      :run-code
                      (list :default-language :mysh
                            :languages
                            (list (list :name :mysh
                                        :executable "/bin/sh"
                                        :arguments '("{script}")
                                        :extension "sh"))
                            :max-source-bytes 1024
                            :max-output-bytes 256
                            :timeout 0.3)))
               (let ((output (m20-call custom-runtime custom-context :run_code
                                       '(:code "printf 'custom-lang'"))))
                 (is (search "language: mysh" output))
                 (is (search "custom-lang" output)))
               (signals tool-outcome-unknown
                 (m20-call custom-runtime custom-context :run_code
                           (list :code (make-string 1100 :initial-element #\x))))
               (let ((output (m20-call custom-runtime custom-context :run_code
                                       (list :code
                                             (format nil "printf '~A'"
                                                     (make-string 500 :initial-element #\z))))))
                 (is (search "[stdout truncated]" output))
                 (is (<= (length output) 700)))
               (signals tool-timeout-error
                 (m20-call custom-runtime custom-context :run_code
                           '(:code "sleep 2" :timeout 0.2)))
               (is (null (uiop:directory-files
                          workspace ".lisp-harness-run-code-*"))))
          (ignore-errors (runtime-close custom-runtime))))
      (let ((disabled-context (make-context))
            (disabled-runtime nil)
            (denied-context (make-context))
            (denied-runtime nil)
            (readonly-context (make-context))
            (readonly-runtime nil))
        (unwind-protect
             (progn
               (setf disabled-runtime
                     (m253-make-runtime disabled-context workspace
                                        :run-code '(:enabled nil)))
               (signals tool-outcome-unknown
                 (m20-call disabled-runtime disabled-context :run_code
                           '(:language "shell" :code "true")))
               (setf denied-runtime
                     (m253-make-runtime denied-context workspace
                                        :approval-hook
                                        (make-instance '<deny-all-approver>)))
               (signals tool-approval-denied
                 (m20-call denied-runtime denied-context :run_code
                           '(:language "shell" :code "true")))
               (setf readonly-runtime
                     (m253-make-runtime readonly-context workspace
                                        :sandbox-mode :read-only))
               (signals sandbox-denied
                 (m20-call readonly-runtime readonly-context :run_code
                           '(:language "shell" :code "true"))))
          (dolist (pair (list (cons disabled-runtime disabled-context)
                              (cons denied-runtime denied-context)
                              (cons readonly-runtime readonly-context)))
            (ignore-errors
             (when (car pair) (runtime-close (car pair))))))))))

;;; Browser and computer-use adapters

(defun m253-browser-fixture ()
  (let ((calls '()))
    (values
     (make-function-browser-adapter
      :name :test-browser
      :functions
      (list
       :open (lambda (args)
               (push (list :open args) calls)
               "browser-1")
       :navigate (lambda (args)
                   (push (list :navigate args) calls)
                   (list :url (getf args :url) :title "Example"))
       :snapshot (lambda (args)
                   (push (list :snapshot args) calls)
                   "page-snapshot")
       :click (lambda (args)
                (push (list :click args) calls)
                "clicked")
       :type (lambda (args)
               (push (list :type args) calls)
               "typed")
       :screenshot (lambda (args)
                     (push (list :screenshot args) calls)
                     (list :format "png" :bytes 12))
       :close (lambda (args)
                (push (list :close args) calls)
                "closed")))
     (lambda () calls))))

(test m253-browser-computer-adapters-policy-and-audit
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (runtime nil)
           (events '()))
      (ensure-directories-exist workspace)
      (multiple-value-bind (browser calls)
          (m253-browser-fixture)
        (let* ((computer-calls '())
               (computer
                 (make-function-computer-use-adapter
                  :name :test-computer
                  :functions
                  (list
                   :screenshot (lambda (args)
                                 (push (list :screenshot args) computer-calls)
                                 (list :screen "1440x900"))
                   :click (lambda (args)
                            (push (list :click args) computer-calls)
                            "clicked")
                   :type (lambda (args)
                           (push (list :type args) computer-calls)
                           "typed")
                   :key (lambda (args)
                          (push (list :key args) computer-calls)
                          "pressed")))))
          (unwind-protect
               (progn
                 (setf runtime
                       (m253-make-runtime context workspace
                                          :browser-adapter browser
                                          :computer-use-adapter computer
                                          :allow-network-p t))
                 (let* ((opened (m253-json
                                 (m20-call runtime context :browser
                                           '(:action "open"
                                             :url "https://example.test")
                                           :observer
                                           (lambda (event) (push event events)))))
                        (session-id (m253-get opened "session_id")))
                   (is (equal "open" (m253-get opened "action")))
                   (is (equal "browser-1" session-id)))
                 (let* ((navigated (m253-json
                                    (m20-call runtime context :browser
                                              '(:action "navigate"
                                                :url "https://example.test/page"))))
                        (result (m253-get navigated "result")))
                   (is (equal "browser-1" (m253-get navigated "session_id")))
                   (is (equal "https://example.test/page" (m253-get result "url")))
                   (is (equal "Example" (m253-get result "title"))))
                 (is (equal "page-snapshot"
                            (m253-get (m253-json
                                       (m20-call runtime context :browser
                                                 '(:action "snapshot")))
                                      "result")))
                 (is (equal "clicked"
                            (m253-get (m253-json
                                       (m20-call runtime context :browser
                                                 '(:action "click" :selector "#go")))
                                      "result")))
                 (is (equal "typed"
                            (m253-get (m253-json
                                       (m20-call runtime context :browser
                                                 '(:action "type" :selector "#q"
                                                   :text "hello")))
                                      "result")))
                 (let ((screenshot (m253-json
                                    (m20-call runtime context :browser
                                              '(:action "screenshot")))))
                   (is (equal "png" (m253-get (m253-get screenshot "result")
                                              "format"))))
                 (is (equal "closed"
                            (m253-get (m253-json
                                       (m20-call runtime context :browser
                                                 '(:action "close")))
                                      "result")))
                 (signals tool-outcome-unknown
                   (m20-call runtime context :browser '(:action "snapshot")))
                 (signals tool-outcome-unknown
                   (m20-call runtime context :browser
                             '(:action "open" :url "file:///etc/passwd")))
                 (signals tool-outcome-unknown
                   (m20-call runtime context :browser
                             '(:action "open" :url "javascript:alert(1)")))
                 (is (> (length (funcall calls)) 0))
                 (let ((event-types (mapcar (lambda (event) (getf event :event))
                                            events)))
                   (is (member :permission event-types))
                   (is (member :sandbox event-types))
                   (is (member :approval-request event-types))
                   (is (member :side-effect-intent event-types)))
                 ;; Computer-use adapter actions
                 (let ((shot (m253-json
                              (m20-call runtime context :computer
                                        '(:action "screenshot")))))
                   (is (equal "1440x900"
                              (m253-get (m253-get shot "result") "screen"))))
                 (is (equal "clicked"
                            (m253-get (m253-json
                                       (m20-call runtime context :computer
                                                 '(:action "click" :x 10 :y 20
                                                   :button "right")))
                                      "result")))
                 (is (equal "typed"
                            (m253-get (m253-json
                                       (m20-call runtime context :computer
                                                 '(:action "type" :text "abc")))
                                      "result")))
                 (is (equal "pressed"
                            (m253-get (m253-json
                                       (m20-call runtime context :computer
                                                 '(:action "key" :key "ENTER")))
                                      "result")))
                 (signals tool-outcome-unknown
                   (m20-call runtime context :computer '(:action "click" :x 1)))
                 (signals tool-outcome-unknown
                   (m20-call runtime context :computer '(:action "unknown")))
                 (is (= 1 (count :click (mapcar #'first computer-calls)))))
            (ignore-errors (and runtime (runtime-close runtime)))))
        ;; Disabled adapters fail closed; network policy blocks browser; approval denial.
        (let ((default-context (make-context))
              (policy-context (make-context))
              (denied-context (make-context))
              (default-runtime nil) (policy-runtime nil) (denied-runtime nil))
          (unwind-protect
               (progn
                 (setf default-runtime (m253-make-runtime default-context workspace))
                 (signals tool-outcome-unknown
                   (m20-call default-runtime default-context :browser
                             '(:action "open" :url "https://example.test")))
                 (signals tool-outcome-unknown
                   (m20-call default-runtime default-context :computer
                             '(:action "screenshot")))
                 (multiple-value-bind (policy-browser policy-calls)
                     (m253-browser-fixture)
                   (declare (ignore policy-calls))
                   (setf policy-runtime
                         (m253-make-runtime policy-context workspace
                                            :browser-adapter policy-browser
                                            :allow-network-p nil))
                   (signals tool-outcome-unknown
                     (m20-call policy-runtime policy-context :browser
                               '(:action "open" :url "https://example.test")))
                   (setf denied-runtime
                         (m253-make-runtime denied-context workspace
                                            :browser-adapter policy-browser
                                            :approval-hook
                                            (make-instance '<deny-all-approver>)))
                   (signals tool-approval-denied
                     (m20-call denied-runtime denied-context :browser
                               '(:action "open" :url "https://example.test")))))
            (dolist (candidate (list default-runtime policy-runtime denied-runtime))
              (ignore-errors (when candidate (runtime-close candidate))))))))))

;;; Worktree enter/exit

(test m253-worktrees-create-enter-exit-remove-and-policy
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (nongit (merge-pathnames "nongit/" directory))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist nongit)
      (m253-init-git-workspace workspace)
      (unwind-protect
           (let ((runtime
                   (setf runtime
                         (m253-make-runtime context workspace
                                            :worktrees
                                            '(:directory ".lisp-harness/worktrees"
                                              :max-worktrees 2)))))
             (let ((listed (m253-json (m20-call runtime context :worktree_list nil))))
               (is (null (m253-json-list-get listed "worktrees"))))
             (signals tool-outcome-unknown
               (m20-call runtime context :worktree_exit nil))
             (signals tool-outcome-unknown
               (m20-call runtime context :worktree_enter '(:name "missing")))
             (let* ((created (m253-json
                              (m20-call runtime context :worktree_create
                                        '(:name "feature"))))
                    (path (m253-get created "path")))
               (is (equal "feature" (m253-get created "name")))
               (is (search ".lisp-harness/worktrees/feature" path))
               (is (probe-file (merge-pathnames ".git" (uiop:ensure-directory-pathname path))))
               (is (not (m253-true-p (m253-get created "active_p"))))
               (signals tool-outcome-unknown
                 (m20-call runtime context :worktree_create '(:name "feature")))
               (signals tool-outcome-unknown
                 (m20-call runtime context :worktree_create '(:name "../escape")))
               (let* ((entered (m253-json
                                (m20-call runtime context :worktree_enter
                                          '(:name "feature")))))
                 (is (m253-true-p (m253-get entered "active_p")))
                 (is (equal "feature" (m253-get entered "name"))))
               (m20-call runtime context :write
                         '(:path "inside.txt" :content "worktree file"))
               (is (probe-file (merge-pathnames "inside.txt" (uiop:ensure-directory-pathname path))))
               (is (not (probe-file (merge-pathnames "inside.txt" workspace))))
               (let ((bash-output (m20-call runtime context :bash
                                            '(:command "pwd"))))
                 (is (search "feature" bash-output)))
               (let ((code-output (m20-call runtime context :run_code
                                            '(:language "shell" :code "pwd"))))
                 (is (search "feature" code-output)))
               (let ((listed (m253-json (m20-call runtime context :worktree_list nil))))
                 (is (= 1 (length (m253-json-list-get listed "worktrees"))))
                 (is (m253-true-p (m253-get (m253-get listed "active") "active_p"))))
               (m20-call runtime context :worktree_exit nil)
               (m20-call runtime context :write
                         '(:path "base.txt" :content "base file"))
               (is (probe-file (merge-pathnames "base.txt" workspace)))
               (is (not (probe-file (merge-pathnames "base.txt"
                                                     (uiop:ensure-directory-pathname path)))))
               (let* ((branch-created
                        (m253-json
                         (m20-call runtime context :worktree_create
                                   '(:name "branch-wt" :branch "feature-branch")))))
                 (is (equal "feature-branch" (m253-get branch-created "branch")))
                 (signals tool-outcome-unknown
                   (m20-call runtime context :worktree_create '(:name "third"))))
               (m20-call runtime context :worktree_enter '(:name "feature"))
               (let ((removed (m253-json
                               (m20-call runtime context :worktree_remove
                                         '(:name "feature")))))
                 (is (m253-true-p (m253-get removed "removed_p")))
                 (is (not (probe-file (uiop:ensure-directory-pathname path)))))
               (let ((listed (m253-json (m20-call runtime context :worktree_list nil))))
                 (is (= 1 (length (m253-json-list-get listed "worktrees"))))
                 (is (eq :null (m253-json-get listed "active"))))
               (m20-call runtime context :worktree_remove '(:name "branch-wt"))
               (signals tool-outcome-unknown
                 (m20-call runtime context :worktree_remove '(:name "branch-wt")))))
        (ignore-errors (and runtime (runtime-close runtime))))
      ;; Non-git workspace, approval denial, and symlink escape checks.
      (let ((nongit-context (make-context))
            (nongit-runtime nil)
            (denied-context (make-context))
            (denied-runtime nil))
        (unwind-protect
             (progn
               (setf nongit-runtime
                     (m253-make-runtime nongit-context nongit))
               (signals tool-outcome-unknown
                 (m20-call nongit-runtime nongit-context :worktree_create
                           '(:name "feature")))
               (setf denied-runtime
                     (m253-make-runtime denied-context workspace
                                        :approval-hook
                                        (make-instance '<deny-all-approver>)))
               (signals tool-approval-denied
                 (m20-call denied-runtime denied-context :worktree_create
                           '(:name "denied"))))
          (dolist (runtime (list nongit-runtime denied-runtime))
            (ignore-errors (when runtime (runtime-close runtime))))))
      (let* ((escape-workspace (merge-pathnames "escape-workspace/" directory))
             (outside (merge-pathnames "outside/" directory)))
        (ensure-directories-exist escape-workspace)
        (ensure-directories-exist outside)
        #+sbcl
        (progn
          (sb-posix:symlink (namestring outside)
                            (namestring (merge-pathnames ".lisp-harness" escape-workspace)))
          (signals worktree-error
            (make-worktree-manager
             :workspace-root escape-workspace
             :config (make-worktree-config))))))))


;;; Output capacity pipeline reuse (M10 spill/artifact)

(test m253-advanced-tool-output-reuses-spill-pipeline
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (artifact-dir (merge-pathnames "artifacts/" directory))
           (big-output (format nil "SPILL-CODE-PREFIX-~A"
                               (make-string 600 :initial-element #\x)))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list
               (list :content ""
                     :tool-calls
                     (list (make-tool-call
                            :id "code-spill"
                            :name :run_code
                            :arguments
                            (list :language "shell"
                                  :code (format nil "printf '~A'" big-output)))))
               "code done")))
           (context (m20-context-with-provider provider))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist artifact-dir)
      (unwind-protect
           (let* ((runtime
                    (setf runtime
                          (m253-make-runtime
                           context workspace
                           :spill-context
                           (list :spill-max-inline-bytes 200
                                 :spill-preview-bytes 32
                                 :spill-enabled t
                                 :artifact-directory (namestring artifact-dir)))))
                  (log (make-session-log)))
             (session-log-append
              log
              (make-message-event :message (make-user-message "Run large code output")
                                  :delivery :normal))
             (let* ((agent (runtime-create-agent
                            runtime
                            :context context
                            :provider-id :fake
                            :model "test-model"
                            :event-log log
                            :max-turns 4))
                    (result (run-agent agent :max-turns 4))
                    (tool-result
                      (find-if (lambda (event)
                                 (typep event '<tool-result-event>))
                               (session-log-events log)))
                    (artifact-event
                      (find-if (lambda (event)
                                 (typep event '<artifact-event>))
                               (session-log-events log))))
               (is (eq :completed (agent-run-result-stop-reason result)))
               (is (not (null tool-result)))
               (is (search "Oversized content spilled to artifact"
                           (tool-result-event-observation tool-result)))
               (is (not (null artifact-event)))
               (let* ((locator (artifact-event-locator artifact-event))
                      (retrieved (m20-call runtime context :read_artifact
                                           (list :locator locator :max-bytes 300))))
                 (is (search "SPILL-CODE-PREFIX-" retrieved)))))
        (ignore-errors (and runtime (runtime-close runtime)))))))
