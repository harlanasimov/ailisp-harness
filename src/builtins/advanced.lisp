(in-package #:ailh-builtins)

;;; M25.3 advanced execution built-in tools

(defun %advanced-json-key (key)
  (json-key-to-string key))

(defun %advanced-json-value (value)
  (cond
    ((or (json-object-p value) (json-array-p value)) value)
    ((or (stringp value) (integerp value) (realp value)) value)
    ((eq value t) t)
    ((null value) nil)
    ((keywordp value)
     (string-downcase (substitute #\_ #\- (symbol-name value))))
    ((and (listp value)
          (evenp (length value))
          (not (null value))
          (keywordp (first value)))
     (make-json-object
      (loop for (key item) on value by #'cddr
            collect (cons (%advanced-json-key key)
                          (%advanced-json-value item)))))
    ((listp value)
     (make-json-array (mapcar #'%advanced-json-value value)))
    (t (princ-to-string value))))

(defun %advanced-json-output (value)
  (json-encode (%advanced-json-value value)))

(defun %advanced-effective-workspace (workspace-directory execution-context)
  (uiop:ensure-directory-pathname
   (%effective-workspace-directory workspace-directory execution-context)))

(defun %advanced-resolve-working-directory (workspace-directory
                                            execution-context
                                            requested)
  (let* ((workspace (%advanced-effective-workspace workspace-directory
                                                   execution-context))
         (directory
           (if requested
               (%resolve-workspace-path workspace requested)
               workspace)))
    (unless (uiop:directory-exists-p directory)
      (%builtin-error "Working directory does not exist or is not a directory: ~A"
                      (namestring directory)))
    directory))

(defun %advanced-check-browser-network (execution-context &optional url)
  (let ((policy (tool-execution-context-sandbox-policy execution-context)))
    (when (and policy
               (not (eq (sandbox-policy-mode policy) :danger-full-access))
               (not (sandbox-policy-allow-network-p policy)))
      (%builtin-error
       "Browser networking is blocked by sandbox policy (enable :ALLOW-NETWORK-P).")))
  (authorize-tool-operation execution-context :network (or url :browser)))

;;; Terminal tools

(defun %tool-terminal-open-definition ()
  (make-tool-definition
   :id :terminal_open
   :description
   "Open a persistent shell session (PTY or pipe) in the workspace; returns a session id for terminal_send/terminal_read/terminal_close."
   :parameters
   (list (make-tool-parameter :name :working-directory :type '(or null string)
                              :default nil
                              :description "Working directory relative to the active workspace.")
         (make-tool-parameter :name :mode :type '(or null string)
                              :default nil
                              :description "Terminal mode: auto, pty, or pipe."))
   :output-type 'string
   :timeout 15
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-terminal-send-definition ()
  (make-tool-definition
   :id :terminal_send
   :description
   "Send input to a persistent terminal session, wait briefly, and return new output."
   :parameters
   (list (make-tool-parameter :name :session-id :type 'string :required-p t
                              :description "Terminal session id from terminal_open.")
         (make-tool-parameter :name :input :type 'string :required-p t
                              :description "Text to write to the shell stdin.")
         (make-tool-parameter :name :newline :type 'boolean :default t
                              :description "Append a newline when input does not end with one.")
         (make-tool-parameter :name :wait-ms :type '(integer 0 60000) :default 200
                              :description "Milliseconds to wait for output (0-60000)."))
   :output-type 'string
   :timeout 30
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-terminal-read-definition ()
  (make-tool-definition
   :id :terminal_read
   :description
   "Drain buffered output from a persistent terminal session."
   :parameters
   (list (make-tool-parameter :name :session-id :type 'string :required-p t
                              :description "Terminal session id.")
         (make-tool-parameter :name :wait-ms :type '(integer 0 60000) :default 0
                              :description "Milliseconds to wait before reading (0-60000)."))
   :output-type 'string
   :timeout 30
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p nil))

(defun %tool-terminal-close-definition ()
  (make-tool-definition
   :id :terminal_close
   :description
   "Close a persistent terminal session and terminate its shell process tree."
   :parameters
   (list (make-tool-parameter :name :session-id :type 'string :required-p t
                              :description "Terminal session id."))
   :output-type 'string
   :timeout 15
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-terminal-list-definition ()
  (make-tool-definition
   :id :terminal_list
   :description
   "List active persistent terminal sessions."
   :parameters nil
   :output-type 'string
   :timeout 10
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun %make-terminal-open-handler (workspace-directory execution-runtime)
  (lambda (arguments execution-context)
    (let* ((execution (or execution-runtime
                          (%builtin-error "Advanced execution runtime is unavailable.")))
           (directory (%advanced-resolve-working-directory
                       workspace-directory execution-context
                       (getf arguments :working-directory)))
           (mode (getf arguments :mode)))
      (authorize-tool-path execution-context directory :read)
      (handler-case
          (%advanced-json-output
           (terminal-manager-open
            (advanced-execution-terminal-manager execution)
            execution-context
            :working-directory directory
            :mode mode))
        (terminal-error (condition)
          (%builtin-error "Terminal open failed: ~A" condition))))))

(defun %make-terminal-send-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (terminal-manager-send
            (advanced-execution-terminal-manager execution)
            execution-context
            (getf arguments :session-id)
            (getf arguments :input)
            :newline (getf arguments :newline)
            :wait-ms (getf arguments :wait-ms)))
        (terminal-error (condition)
          (%builtin-error "Terminal send failed: ~A" condition))))))

(defun %make-terminal-read-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (terminal-manager-read
            (advanced-execution-terminal-manager execution)
            execution-context
            (getf arguments :session-id)
            :wait-ms (getf arguments :wait-ms)))
        (terminal-error (condition)
          (%builtin-error "Terminal read failed: ~A" condition))))))

(defun %make-terminal-close-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (terminal-manager-close
            (advanced-execution-terminal-manager execution)
            (getf arguments :session-id)
            :execution-context execution-context))
        (terminal-error (condition)
          (%builtin-error "Terminal close failed: ~A" condition))))))

(defun %make-terminal-list-handler (execution-runtime)
  (lambda (arguments execution-context)
    (declare (ignore arguments execution-context))
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (%advanced-json-output
       (list :sessions
             (make-json-array
              (mapcar #'%advanced-json-value
                      (terminal-manager-list
                       (advanced-execution-terminal-manager execution)))))))))

;;; run_code tool

(defun %tool-run-code-definition ()
  (make-tool-definition
   :id :run_code
   :description
   "Run source code in an external language runtime inside the sandboxed process boundary; never evaluates code in the harness Lisp image."
   :parameters
   (list (make-tool-parameter :name :code :type 'string :required-p t
                              :description "Program source text to execute.")
         (make-tool-parameter :name :language :type '(or null string)
                              :default nil
                              :description "Configured language name (default: configuration default, usually shell).")
         (make-tool-parameter :name :timeout :type '(or null real)
                              :default nil
                              :description "Optional timeout in seconds.")
         (make-tool-parameter :name :max-output-bytes :type '(integer 1)
                              :default 65536
                              :description "Maximum stdout/stderr bytes returned per stream.")
         (make-tool-parameter :name :working-directory :type '(or null string)
                              :default nil
                              :description "Working directory relative to the active workspace.")
         (make-tool-parameter :name :arguments :type '(or null list)
                              :default nil
                              :description "Optional list of extra string arguments appended after the script path."))
   :output-type 'string
   :timeout 120
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %make-run-code-handler (workspace-directory execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (let* ((workspace (%advanced-effective-workspace workspace-directory
                                                       execution-context))
             (directory (%advanced-resolve-working-directory
                         workspace-directory execution-context
                         (getf arguments :working-directory))))
        (handler-case
            (run-code-adapter-execute
             (advanced-execution-run-code-adapter execution)
             execution-context workspace directory arguments)
          (code-execution-error (condition)
            (%builtin-error "~A" condition)))))))

;;; Browser and computer-use tools

(defun %tool-browser-definition ()
  (make-tool-definition
   :id :browser
   :description
   "Drive a configured browser adapter: action open|navigate|snapshot|click|type|screenshot|close with session-id, url, selector, and text fields."
   :parameters
   (list (make-tool-parameter :name :action :type 'string :required-p t
                              :description "Action: open, navigate, snapshot, click, type, screenshot, or close.")
         (make-tool-parameter :name :session-id :type '(or null string)
                              :default nil
                              :description "Browser session id (defaults to the most recently opened session).")
         (make-tool-parameter :name :url :type '(or null string)
                              :default nil
                              :description "HTTP(S) URL for open/navigate.")
         (make-tool-parameter :name :selector :type '(or null string)
                              :default nil
                              :description "CSS/text selector for click/type.")
         (make-tool-parameter :name :text :type '(or null string)
                              :default nil
                              :description "Text to type."))
   :output-type 'string
   :timeout 60
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-computer-definition ()
  (make-tool-definition
   :id :computer
   :description
   "Drive a configured computer-use adapter: action screenshot|click|type|key with x, y, button, text, and key fields."
   :parameters
   (list (make-tool-parameter :name :action :type 'string :required-p t
                              :description "Action: screenshot, click, type, or key.")
         (make-tool-parameter :name :x :type '(or null integer)
                              :default nil
                              :description "Screen x coordinate for click.")
         (make-tool-parameter :name :y :type '(or null integer)
                              :default nil
                              :description "Screen y coordinate for click.")
         (make-tool-parameter :name :button :type '(or null string)
                              :default nil
                              :description "Mouse button for click (default left).")
         (make-tool-parameter :name :text :type '(or null string)
                              :default nil
                              :description "Text for type.")
         (make-tool-parameter :name :key :type '(or null string)
                              :default nil
                              :description "Key name for key."))
   :output-type 'string
   :timeout 60
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %make-browser-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable.")))
          (action (getf arguments :action)))
      (when (member (string-downcase action) '("open" "navigate") :test #'string=)
        (%advanced-check-browser-network execution-context (getf arguments :url)))
      (handler-case
          (%advanced-json-output
           (advanced-execution-browser-action
            execution action
            :session-id (getf arguments :session-id)
            :url (getf arguments :url)
            :selector (getf arguments :selector)
            :text (getf arguments :text)
            :execution-context execution-context))
        (browser-adapter-error (condition)
          (%builtin-error "Browser action failed: ~A" condition))))))

(defun %make-computer-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (advanced-execution-computer-action
            execution (getf arguments :action)
            :x (getf arguments :x)
            :y (getf arguments :y)
            :button (getf arguments :button)
            :text (getf arguments :text)
            :key (getf arguments :key)
            :execution-context execution-context))
        (computer-use-adapter-error (condition)
          (%builtin-error "Computer action failed: ~A" condition))))))

;;; Worktree tools

(defun %tool-worktree-create-definition ()
  (make-tool-definition
   :id :worktree_create
   :description
   "Create a git worktree under .ailisp-harness/worktrees for the workspace; optional branch creates a new branch."
   :parameters
   (list (make-tool-parameter :name :name :type 'string :required-p t
                              :description "Safe worktree name (letters, digits, _ . -).")
         (make-tool-parameter :name :branch :type '(or null string)
                              :default nil
                              :description "Optional new branch name for the worktree."))
   :output-type 'string
   :timeout 60
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-worktree-enter-definition ()
  (make-tool-definition
   :id :worktree_enter
   :description
   "Make an existing worktree the active workspace for this agent's subsequent tools."
   :parameters
   (list (make-tool-parameter :name :name :type 'string :required-p t
                              :description "Worktree name."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p nil))

(defun %tool-worktree-exit-definition ()
  (make-tool-definition
   :id :worktree_exit
   :description
   "Restore the base workspace as the active workspace for this agent."
   :parameters nil
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p nil))

(defun %tool-worktree-list-definition ()
  (make-tool-definition
   :id :worktree_list
   :description
   "List managed worktrees and which one is active for this agent."
   :parameters nil
   :output-type 'string
   :timeout 10
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun %tool-worktree-remove-definition ()
  (make-tool-definition
   :id :worktree_remove
   :description
   "Remove a managed git worktree and optionally clear it as active."
   :parameters
   (list (make-tool-parameter :name :name :type 'string :required-p t
                              :description "Worktree name."))
   :output-type 'string
   :timeout 60
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %make-worktree-create-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (worktree-manager-create
            (advanced-execution-worktree-manager execution)
            execution-context
            (getf arguments :name)
            :branch (getf arguments :branch)))
        (worktree-error (condition)
          (%builtin-error "Worktree create failed: ~A" condition))))))

(defun %make-worktree-enter-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (worktree-manager-enter
            (advanced-execution-worktree-manager execution)
            execution-context (getf arguments :name)))
        (worktree-error (condition)
          (%builtin-error "Worktree enter failed: ~A" condition))))))

(defun %make-worktree-exit-handler (execution-runtime)
  (lambda (arguments execution-context)
    (declare (ignore arguments))
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (worktree-manager-exit
            (advanced-execution-worktree-manager execution) execution-context))
        (worktree-error (condition)
          (%builtin-error "Worktree exit failed: ~A" condition))))))

(defun %make-worktree-list-handler (execution-runtime)
  (lambda (arguments execution-context)
    (declare (ignore arguments))
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (%advanced-json-output
       (list :worktrees
             (make-json-array
              (mapcar #'%advanced-json-value
                      (worktree-manager-list
                       (advanced-execution-worktree-manager execution)
                       :execution-context execution-context)))
             :active
             (worktree-manager-active
              (advanced-execution-worktree-manager execution)
              execution-context))))))

(defun %make-worktree-remove-handler (execution-runtime)
  (lambda (arguments execution-context)
    (let ((execution (or execution-runtime
                         (%builtin-error "Advanced execution runtime is unavailable."))))
      (handler-case
          (%advanced-json-output
           (worktree-manager-remove
            (advanced-execution-worktree-manager execution)
            execution-context (getf arguments :name)))
        (worktree-error (condition)
          (%builtin-error "Worktree remove failed: ~A" condition))))))

(defun builtin-advanced-definitions ()
  (list (%tool-terminal-open-definition)
        (%tool-terminal-send-definition)
        (%tool-terminal-read-definition)
        (%tool-terminal-close-definition)
        (%tool-terminal-list-definition)
        (%tool-run-code-definition)
        (%tool-browser-definition)
        (%tool-computer-definition)
        (%tool-worktree-create-definition)
        (%tool-worktree-enter-definition)
        (%tool-worktree-exit-definition)
        (%tool-worktree-list-definition)
        (%tool-worktree-remove-definition)))

(defun make-advanced-handlers (workspace-directory execution-runtime)
  (list :terminal_open (%make-terminal-open-handler workspace-directory execution-runtime)
        :terminal_send (%make-terminal-send-handler execution-runtime)
        :terminal_read (%make-terminal-read-handler execution-runtime)
        :terminal_close (%make-terminal-close-handler execution-runtime)
        :terminal_list (%make-terminal-list-handler execution-runtime)
        :run_code (%make-run-code-handler workspace-directory execution-runtime)
        :browser (%make-browser-handler execution-runtime)
        :computer (%make-computer-handler execution-runtime)
        :worktree_create (%make-worktree-create-handler execution-runtime)
        :worktree_enter (%make-worktree-enter-handler execution-runtime)
        :worktree_exit (%make-worktree-exit-handler execution-runtime)
        :worktree_list (%make-worktree-list-handler execution-runtime)
        :worktree_remove (%make-worktree-remove-handler execution-runtime)))
