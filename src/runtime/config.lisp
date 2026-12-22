(in-package #:lisp-harness.runtime)

;;; Runtime configuration for profile v2 and programmatic assembly

(defparameter +runtime-profile-keys+
  '(:workspace-root :workspace-directory :additional-roots
    :sandbox-mode :approval-policy :allow-network-p
    :mcp-servers :lsp-servers :skill-directories
    :workflow-directories :subagent-max-active :subagent-max-depth
    :subagent-session-directory
    :enabled-tools :disabled-tools :web
    :terminal :run-code :worktrees
    :bundles :disabled-bundles
    :attachment-directory :attachment-max-files :attachment-max-image-bytes
    :attachment-max-file-bytes :attachment-max-total-bytes
    :instruction-files :instruction-max-file-bytes :instruction-max-total-bytes
    :context)
  "Profile keys consumed by the default runtime assembly.")

(defparameter +runtime-context-keys+
  '(:context-window :output-reserve :pressure-threshold :critical-threshold
    :keep-recent-turns :keep-recent-events :prune-tool-results
    :keep-recent-tool-results :max-summary-chars
    :spill-max-inline-bytes :spill-preview-bytes :spill-enabled
    :artifact-directory)
  "Allowed keys in the profile :CONTEXT runtime section.")

(defparameter +runtime-mcp-config-keys+
  '(:id :transport :command :arguments :environment :working-directory
    :url :headers :timeout :allow-tools :deny-tools :tool-loading-policy
    :auto-approve-read-only-p :require-approval-for-writes-p
    :authorization :roots :sampling-policy :sampling-max-tokens
    :elicitation-policy))

(defparameter +runtime-lsp-config-keys+
  '(:id :command :arguments :environment :working-directory
    :language-id :workspace-roots :timeout))

(defparameter +runtime-web-config-keys+
  '(:enabled :allowed-domains :denied-domains :max-redirects :max-bytes
    :timeout :search-backend :search-endpoint :search-api-key-env
    :allow-private-network-p))

(defparameter +runtime-default-bundles+
  '(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)
  "Default pluggable capability bundles enabled by runtime assembly.")

(defun runtime-bundle-definitions ()
  "Return safe metadata for pluggable runtime capability bundles."
  (list
   (list :id :builtin-tools
         :description "Built-in filesystem, shell, web, interaction, and artifact tools (M20)."
         :default-enabled-p t)
   (list :id :workspace-instructions
         :description "Workspace instruction discovery and prompt synchronization."
         :default-enabled-p t)
   (list :id :orchestration
         :description "Skills, planning/tasks/goals, jobs, subagents, and workflow tools (M23)."
         :default-enabled-p t)
   (list :id :mcp
         :description "MCP server manager startup and tool/prompt integration."
         :default-enabled-p t)
   (list :id :lsp
         :description "LSP server manager startup and navigation tool integration."
         :default-enabled-p t)))

(defun %runtime-normalize-bundle-list (value description)
  (unless (listp value)
    (%runtime-invalid "~A must be a list of bundle names, got ~S." description value))
  (let ((known (mapcar (lambda (entry) (getf entry :id))
                       (runtime-bundle-definitions)))
        (result '())
        (seen '()))
    (dolist (item value)
      (let ((name (cond
                    ((keywordp item) item)
                    ((and (stringp item) (plusp (length item)))
                     (intern (string-upcase (substitute #\- #\_ item)) :keyword))
                    ((and (symbolp item) item)
                     (intern (string-upcase
                              (substitute #\- #\_ (symbol-name item)))
                             :keyword))
                    (t nil))))
        (unless (and name (member name known :test #'eq))
          (%runtime-invalid "Unknown ~A ~S; expected one of ~{~S~^, ~}."
                            description item known))
        (unless (member name seen :test #'eq)
          (push name seen)
          (setf result (append result (list name))))))
    result))

(defun %runtime-invalid (format-control &rest arguments)
  (error 'invalid-runtime-config
         :reason (apply #'format nil format-control arguments)))

(defun %runtime-plist-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %runtime-value (plist key default)
  (if (%runtime-plist-key-p plist key)
      (getf plist key)
      default))

(defun %runtime-proper-list-p (value)
  (handler-case
      (progn (length value) t)
    (error () nil)))

(defun %runtime-proper-plist-p (value &key allow-nil)
  (cond
    ((null value) allow-nil)
    ((not (listp value)) nil)
    (t (handler-case
           (progn (length value) t)
         (error () nil)))))

(defun %runtime-validate-plist-keys (plist allowed description)
  (unless (and (%runtime-proper-plist-p plist :allow-nil t)
               (evenp (length plist)))
    (%runtime-invalid "~A must be a property list, got ~S." description plist))
  (let ((seen '()))
    (loop for (key nil) on plist by #'cddr
          do (unless (keywordp key)
               (%runtime-invalid "~A key ~S must be a keyword." description key))
             (unless (member key allowed :test #'eq)
               (%runtime-invalid "Unknown ~A key ~S." description key))
             (when (member key seen :test #'eq)
               (%runtime-invalid "Duplicate ~A key ~S." description key))
             (push key seen))
  plist))

(defun %runtime-normalize-keyword (value description allowed &key allow-string)
  (let ((keyword
          (cond
            ((keywordp value) value)
            ((and allow-string (stringp value))
             (intern (string-upcase value) :keyword))
            ((and allow-string (symbolp value))
             (intern (string-upcase (symbol-name value)) :keyword))
            (t nil))))
    (unless (and keyword (member keyword allowed :test #'eq))
      (%runtime-invalid "~A must be one of ~{~S~^, ~}; got ~S."
                        description allowed value))
    keyword))

(defun %runtime-boolean (value description)
  (unless (member value '(t nil) :test #'eq)
    (%runtime-invalid "~A must be T or NIL, got ~S." description value))
  value)

(defun %runtime-resolve-pathname (value base &key directory)
  (unless (or (stringp value) (pathnamep value))
    (%runtime-invalid "Path must be a string or pathname, got ~S." value))
  (let* ((raw (if (pathnamep value) value (pathname value)))
         (merged (if (eq :absolute (first (pathname-directory raw)))
                     raw
                     (merge-pathnames raw base))))
    (if directory
        (uiop:ensure-directory-pathname merged)
        merged)))

(defun %runtime-canonical-directory (value base description &key allow-nil)
  (when (and (null value) allow-nil)
    (return-from %runtime-canonical-directory nil))
  (let ((directory (%runtime-resolve-pathname value base :directory t)))
    (handler-case
        (let ((true (truename directory)))
          (when (pathname-name true)
            (%runtime-invalid "~A must be a directory: ~S." description value))
          (uiop:ensure-directory-pathname true))
      (invalid-runtime-config (condition) (error condition))
      (error (condition)
        (%runtime-invalid "~A is not an existing directory ~S: ~A"
                          description value condition)))))

(defun %runtime-directory-inside-p (directory root)
  (let ((target (pathname-directory directory))
        (base (pathname-directory root)))
    (and (listp target) (listp base)
         (>= (length target) (length base))
         (equal (subseq target 0 (length base)) base))))

(defun %runtime-path-string (pathname)
  (and pathname (namestring pathname)))

(defun %runtime-normalize-tool-names (value description)
  (unless (or (null value) (%runtime-proper-list-p value))
    (%runtime-invalid "~A must be a list of tool names, got ~S." description value))
  (let ((names '()))
    (dolist (item value (nreverse names))
      (let ((name (cond
                    ((stringp item) (string-upcase item))
                    ((symbolp item) (string-upcase (symbol-name item)))
                    (t nil))))
        (unless (and name (plusp (length name)))
          (%runtime-invalid "~A entries must be non-empty strings or symbols, got ~S."
                            description item))
        (push name names)))))

(defun %runtime-normalize-directory-list (value base description)
  (unless (or (null value) (%runtime-proper-list-p value))
    (%runtime-invalid "~A must be a list of directories, got ~S." description value))
  (let ((directories '()))
    (dolist (item value (nreverse directories))
      (let ((directory (%runtime-canonical-directory item base description)))
        (unless (member directory directories :test #'equal)
          (push directory directories))))))

(defun %runtime-normalize-command-path (value base description)
  (unless (or (stringp value) (pathnamep value))
    (%runtime-invalid "~A must be a string or pathname, got ~S." description value))
  (let* ((resolved (%runtime-resolve-pathname value base)))
    (namestring resolved)))

(defun %runtime-normalize-instruction-filenames (value)
  (when (null value)
    (return-from %runtime-normalize-instruction-filenames nil))
  (unless (%runtime-proper-list-p value)
    (%runtime-invalid ":INSTRUCTION-FILES must be a list of filenames, got ~S." value))
  (let ((filenames '()))
    (dolist (item value (nreverse filenames))
      (unless (and (stringp item)
                   (plusp (length item))
                   (not (find #\/ item))
                   (not (find #\\ item))
                   (not (string= item "."))
                   (not (string= item "..")))
        (%runtime-invalid "Invalid instruction filename ~S." item))
      (push item filenames))))

(defun %runtime-normalize-mcp-config-item (item base)
  (cond
    ((typep item '<mcp-server-config>) item)
    ((not (listp item))
     (%runtime-invalid "MCP server configuration must be a plist, got ~S." item))
    (t
     (%runtime-validate-plist-keys item +runtime-mcp-config-keys+ "MCP server configuration")
     (let ((plist (copy-list item)))
       (when (%runtime-plist-key-p plist :command)
         (let ((command (getf plist :command)))
           (when command
             (setf (getf plist :command)
                   (%runtime-normalize-command-path command base "MCP command")))))
       (when (%runtime-plist-key-p plist :working-directory)
         (let ((directory (getf plist :working-directory)))
           (when directory
             (setf (getf plist :working-directory)
                   (namestring (%runtime-canonical-directory
                                directory base "MCP working directory"))))))
       (when (%runtime-plist-key-p plist :roots)
         (let ((roots (getf plist :roots)))
           (when roots
             (unless (%runtime-proper-list-p roots)
               (%runtime-invalid "MCP roots must be a list, got ~S." roots))
             (setf (getf plist :roots)
                   (mapcar (lambda (root)
                             (if (and (stringp root)
                                      (uiop:string-prefix-p "file://" root))
                                 root
                                 (namestring (%runtime-canonical-directory
                                              root base "MCP root"))))
                           roots)))))
       (handler-case
           (apply #'make-mcp-server-config plist)
         (invalid-runtime-config (condition) (error condition))
         (error (condition)
           (if (typep condition 'integration-error)
               (%runtime-invalid "Invalid MCP server configuration: ~A" condition)
               (error condition))))))))

(defun %runtime-normalize-lsp-config-item (item base)
  (cond
    ((typep item '<lsp-server-config>) item)
    ((not (listp item))
     (%runtime-invalid "LSP server configuration must be a plist, got ~S." item))
    (t
     (%runtime-validate-plist-keys item +runtime-lsp-config-keys+ "LSP server configuration")
     (let ((plist (copy-list item)))
       (when (%runtime-plist-key-p plist :command)
         (let ((command (getf plist :command)))
           (when command
             (setf (getf plist :command)
                   (%runtime-normalize-command-path command base "LSP command")))))
       (when (%runtime-plist-key-p plist :working-directory)
         (let ((directory (getf plist :working-directory)))
           (when directory
             (setf (getf plist :working-directory)
                   (namestring (%runtime-canonical-directory
                                directory base "LSP working directory"))))))
       (when (%runtime-plist-key-p plist :workspace-roots)
         (let ((roots (getf plist :workspace-roots)))
           (when roots
             (unless (%runtime-proper-list-p roots)
               (%runtime-invalid "LSP workspace roots must be a list, got ~S." roots))
             (setf (getf plist :workspace-roots)
                   (mapcar (lambda (root)
                             (namestring (%runtime-canonical-directory
                                          root base "LSP workspace root")))
                           roots)))))
       (handler-case
           (apply #'make-lsp-server-config plist)
         (invalid-runtime-config (condition) (error condition))
         (error (condition)
           (if (typep condition 'integration-error)
               (%runtime-invalid "Invalid LSP server configuration: ~A" condition)
               (error condition))))))))

(defun %runtime-normalize-server-list (value base constructor description)
  (unless (or (null value) (%runtime-proper-list-p value))
    (%runtime-invalid "~A must be a list of server configurations, got ~S."
                      description value))
  (let ((configs '())
        (ids (make-hash-table :test #'equal)))
    (dolist (item value (nreverse configs))
      (let ((config (funcall constructor item base)))
        (let ((id (if (typep config '<mcp-server-config>)
                      (mcp-server-config-id config)
                      (lsp-server-config-id config))))
          (when (nth-value 1 (gethash id ids))
            (%runtime-invalid "Duplicate ~A server id ~S." description id))
          (setf (gethash id ids) t))
        (push config configs)))))

(defun %runtime-normalize-web-config (value)
  (cond
    ((null value) (make-web-config))
    ((typep value '<web-config>) value)
    ((listp value)
     (%runtime-validate-plist-keys value +runtime-web-config-keys+ "Profile :WEB")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (%runtime-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :allowed-domains :allowed-domains)
         (maybe :denied-domains :denied-domains)
         (maybe :max-redirects :max-redirects)
         (maybe :max-bytes :max-bytes)
         (maybe :timeout :timeout)
         (maybe :search-backend :search-backend)
         (maybe :search-endpoint :search-endpoint)
         (maybe :search-api-key-env :search-api-key-env)
         (maybe :allow-private-network-p :allow-private-network-p))
       (handler-case
           (apply #'make-web-config args)
         (builtin-tool-error (condition)
           (%runtime-invalid "Invalid Profile :WEB configuration: ~A" condition))
         (error (condition)
           (%runtime-invalid "Invalid Profile :WEB configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :WEB must be a plist or <WEB-CONFIG>, got ~S." value))))

(defun %runtime-normalize-terminal-config (value)
  (cond
    ((null value) (make-terminal-config))
    ((typep value '<terminal-config>) value)
    ((listp value)
     (%runtime-validate-plist-keys value +terminal-config-keys+ "Profile :TERMINAL")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (%runtime-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :max-sessions :max-sessions)
         (maybe :max-buffer-bytes :max-buffer-bytes)
         (maybe :max-output-bytes :max-output-bytes)
         (maybe :default-timeout :default-timeout)
         (maybe :default-mode :default-mode)
         (maybe :shell :shell))
       (handler-case
           (apply #'make-terminal-config args)
         (error (condition)
           (%runtime-invalid "Invalid Profile :TERMINAL configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :TERMINAL must be a plist or <TERMINAL-CONFIG>, got ~S."
                       value))))

(defun %runtime-normalize-code-language (entry)
  (unless (and (listp entry) (evenp (length entry)))
    (%runtime-invalid "Profile :RUN-CODE language must be a plist, got ~S." entry))
  (%runtime-validate-plist-keys entry +run-code-language-keys+
                                "Profile :RUN-CODE language")
  (let ((args '()))
    (flet ((maybe (key target)
             (when (%runtime-plist-key-p entry key)
               (setf args (append args (list target (getf entry key)))))))
      (maybe :name :name)
      (maybe :executable :executable)
      (maybe :arguments :arguments)
      (maybe :extension :extension))
    args))

(defun %runtime-normalize-run-code-config (value)
  (cond
    ((null value) (make-run-code-config))
    ((typep value '<run-code-config>) value)
    ((listp value)
     (%runtime-validate-plist-keys value +run-code-config-keys+
                                   "Profile :RUN-CODE")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (%runtime-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :max-source-bytes :max-source-bytes)
         (maybe :timeout :timeout)
         (maybe :max-output-bytes :max-output-bytes)
         (maybe :default-language :default-language)
         (when (%runtime-plist-key-p value :languages)
           (let ((languages (getf value :languages)))
             (unless (listp languages)
               (%runtime-invalid "Profile :RUN-CODE :LANGUAGES must be a list, got ~S."
                                 languages))
             (setf args
                   (append args
                           (list :languages
                                 (mapcar #'%runtime-normalize-code-language
                                         languages)))))))
       (handler-case
           (apply #'make-run-code-config args)
         (error (condition)
           (%runtime-invalid "Invalid Profile :RUN-CODE configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :RUN-CODE must be a plist or <RUN-CODE-CONFIG>, got ~S."
                       value))))

(defun %runtime-normalize-worktree-config (value)
  (cond
    ((null value) (make-worktree-config))
    ((typep value '<worktree-config>) value)
    ((listp value)
     (%runtime-validate-plist-keys value +worktree-config-keys+
                                   "Profile :WORKTREES")
     (let ((args '()))
       (flet ((maybe (key target)
                (when (%runtime-plist-key-p value key)
                  (setf args (append args (list target (getf value key)))))))
         (maybe :enabled :enabled-p)
         (maybe :directory :directory)
         (maybe :max-worktrees :max-worktrees)
         (maybe :git-executable :git-executable))
       (handler-case
           (apply #'make-worktree-config args)
         (error (condition)
           (%runtime-invalid "Invalid Profile :WORKTREES configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :WORKTREES must be a plist or <WORKTREE-CONFIG>, got ~S."
                       value))))

(defclass <runtime-config> ()
  ((id :initarg :id :reader runtime-config-id)
   (workspace-root :initarg :workspace-root :reader runtime-config-workspace-root)
   (workspace-directory :initarg :workspace-directory
                        :reader runtime-config-workspace-directory)
   (instruction-filenames :initarg :instruction-filenames
                          :reader runtime-config-instruction-filenames)
   (instruction-max-file-bytes :initarg :instruction-max-file-bytes
                               :reader runtime-config-instruction-max-file-bytes)
   (instruction-max-total-bytes :initarg :instruction-max-total-bytes
                                :reader runtime-config-instruction-max-total-bytes)
   (additional-roots :initarg :additional-roots
                     :reader runtime-config-additional-roots)
   (sandbox-mode :initarg :sandbox-mode :reader runtime-config-sandbox-mode)
   (approval-policy :initarg :approval-policy
                    :reader runtime-config-approval-policy)
   (allow-network-p :initarg :allow-network-p
                    :reader runtime-config-allow-network-p)
   (mcp-servers :initarg :mcp-servers :initform nil
                :reader runtime-config-mcp-servers)
   (lsp-servers :initarg :lsp-servers :initform nil
                :reader runtime-config-lsp-servers)
   (bundles :initarg :bundles :initform +runtime-default-bundles+
            :reader runtime-config-bundles)
   (disabled-bundles :initarg :disabled-bundles :initform nil
                     :reader runtime-config-disabled-bundles)
   (attachment-directory :initarg :attachment-directory :initform nil
                         :reader runtime-config-attachment-directory)
   (attachment-max-files :initarg :attachment-max-files
                         :initform +attachment-max-files+
                         :reader runtime-config-attachment-max-files)
   (attachment-max-image-bytes :initarg :attachment-max-image-bytes
                               :initform +attachment-max-image-bytes+
                               :reader runtime-config-attachment-max-image-bytes)
   (attachment-max-file-bytes :initarg :attachment-max-file-bytes
                              :initform +attachment-max-file-bytes+
                              :reader runtime-config-attachment-max-file-bytes)
   (attachment-max-total-bytes :initarg :attachment-max-total-bytes
                               :initform +attachment-max-total-bytes+
                               :reader runtime-config-attachment-max-total-bytes)
   (skill-directories :initarg :skill-directories :initform nil
                      :reader runtime-config-skill-directories)
   (workflow-directories :initarg :workflow-directories :initform nil
                         :reader runtime-config-workflow-directories)
   (subagent-max-active :initarg :subagent-max-active :initform 4
                        :reader runtime-config-subagent-max-active)
   (subagent-max-depth :initarg :subagent-max-depth :initform 2
                       :reader runtime-config-subagent-max-depth)
   (subagent-session-directory :initarg :subagent-session-directory :initform nil
                               :reader runtime-config-subagent-session-directory)
   (enabled-tools :initarg :enabled-tools :initform nil
                  :reader runtime-config-enabled-tools)
   (disabled-tools :initarg :disabled-tools :initform nil
                   :reader runtime-config-disabled-tools)
   (web :initarg :web :initform (make-web-config)
        :reader runtime-config-web)
   (terminal :initarg :terminal :initform (make-terminal-config)
             :reader runtime-config-terminal)
   (run-code :initarg :run-code :initform (make-run-code-config)
             :reader runtime-config-run-code)
   (worktrees :initarg :worktrees :initform (make-worktree-config)
              :reader runtime-config-worktrees)
   (context-window :initarg :context-window :initform 8192
                   :reader runtime-config-context-window)
   (output-reserve :initarg :output-reserve :initform 0
                   :reader runtime-config-output-reserve)
   (pressure-threshold :initarg :pressure-threshold :initform 0.75
                       :reader runtime-config-pressure-threshold)
   (critical-threshold :initarg :critical-threshold :initform 0.9
                       :reader runtime-config-critical-threshold)
   (keep-recent-turns :initarg :keep-recent-turns :initform 1
                      :reader runtime-config-keep-recent-turns)
   (keep-recent-events :initarg :keep-recent-events :initform 4
                       :reader runtime-config-keep-recent-events)
   (prune-tool-results-p :initarg :prune-tool-results-p :initform t
                         :reader runtime-config-prune-tool-results-p)
   (keep-recent-tool-results :initarg :keep-recent-tool-results :initform 2
                             :reader runtime-config-keep-recent-tool-results)
   (max-summary-chars :initarg :max-summary-chars :initform 4000
                      :reader runtime-config-max-summary-chars)
   (spill-max-inline-bytes :initarg :spill-max-inline-bytes :initform 2048
                           :reader runtime-config-spill-max-inline-bytes)
   (spill-preview-bytes :initarg :spill-preview-bytes :initform 256
                        :reader runtime-config-spill-preview-bytes)
   (spill-enabled-p :initarg :spill-enabled-p :initform t
                    :reader runtime-config-spill-enabled-p)
   (artifact-directory :initarg :artifact-directory :initform nil
                       :reader runtime-config-artifact-directory))
  (:documentation "Validated profile runtime configuration for assembly."))

(defun %runtime-get-or (plist key default)
  (if (%runtime-plist-key-p plist key) (getf plist key) default))

(defun %runtime-integer-option (value description &key minimum)
  (unless (and (integerp value)
               (or (null minimum) (>= value minimum)))
    (if minimum
        (%runtime-invalid "~A must be an integer >= ~D, got ~S."
                          description minimum value)
        (%runtime-invalid "~A must be an integer, got ~S." description value)))
  value)

(defun %runtime-real-option (value description)
  (unless (realp value)
    (%runtime-invalid "~A must be a real number, got ~S." description value))
  value)

(defun make-runtime-config (&key (id "default")
                                 workspace-root
                                 workspace-directory
                                 (instruction-filenames '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
                                 (instruction-max-file-bytes 16384)
                                 (instruction-max-total-bytes 65536)
                                 (additional-roots '())
                                 (sandbox-mode :workspace-write)
                                 (approval-policy :ask)
                                 (allow-network-p nil)
                                 (mcp-servers '())
                                 (lsp-servers '())
                                 (bundles nil bundles-supplied-p)
                                 (disabled-bundles '())
                                 attachment-directory
                                 (attachment-max-files +attachment-max-files+)
                                 (attachment-max-image-bytes +attachment-max-image-bytes+)
                                 (attachment-max-file-bytes +attachment-max-file-bytes+)
                                 (attachment-max-total-bytes +attachment-max-total-bytes+)
                                 (skill-directories '())
                                 (workflow-directories '())
                                 (subagent-max-active 4)
                                 (subagent-max-depth 2)
                                 subagent-session-directory
                                 (enabled-tools nil)
                                 (disabled-tools nil)
                                 web
                                 terminal
                                 run-code
                                 worktrees
                                 (context-window 8192)
                                 (output-reserve 0)
                                 (pressure-threshold 0.75)
                                 (critical-threshold 0.9)
                                 (keep-recent-turns 1)
                                 (keep-recent-events 4)
                                 (prune-tool-results-p t)
                                 (keep-recent-tool-results 2)
                                 (max-summary-chars 4000)
                                 (spill-max-inline-bytes 2048)
                                 (spill-preview-bytes 256)
                                 (spill-enabled-p t)
                                 artifact-directory
                                 (base-directory (uiop:getcwd)))
  "Create and validate a <RUNTIME-CONFIG>."
  (unless (and (stringp id) (plusp (length id)))
    (%runtime-invalid "Runtime id must be a non-empty string, got ~S." id))
  (let* ((base (or (and (pathnamep base-directory) base-directory)
                   (uiop:ensure-directory-pathname
                    (if (stringp base-directory) base-directory (uiop:getcwd)))))
         (root (%runtime-canonical-directory
                (or workspace-root (uiop:getcwd)) base "Workspace root"))
         (directory (%runtime-canonical-directory
                     (or workspace-directory root) base "Workspace directory"))
         (normalized-filenames (%runtime-normalize-instruction-filenames
                                 instruction-filenames))
         (max-file (%runtime-integer-option
                    instruction-max-file-bytes
                    ":INSTRUCTION-MAX-FILE-BYTES" :minimum 1))
         (max-total (%runtime-integer-option
                     instruction-max-total-bytes
                     ":INSTRUCTION-MAX-TOTAL-BYTES" :minimum 1))
         (sandbox-mode (%runtime-normalize-keyword
                        sandbox-mode "Sandbox mode"
                        '(:read-only :workspace-write :danger-full-access)
                        :allow-string t))
         (approval-policy (%runtime-normalize-keyword
                           approval-policy "Approval policy"
                           '(:ask :never) :allow-string t))
         (allow-network-p (%runtime-boolean allow-network-p ":ALLOW-NETWORK-P"))
         (additional (%runtime-normalize-directory-list
                      additional-roots base ":ADDITIONAL-ROOTS"))
         (mcp-configs (%runtime-normalize-server-list
                       mcp-servers base #'%runtime-normalize-mcp-config-item
                       "MCP server"))
         (lsp-configs (%runtime-normalize-server-list
                       lsp-servers base #'%runtime-normalize-lsp-config-item
                       "LSP server"))
         (normalized-bundles
           (%runtime-normalize-bundle-list
            (if bundles-supplied-p bundles +runtime-default-bundles+)
            ":BUNDLES"))
         (normalized-disabled-bundles
           (%runtime-normalize-bundle-list disabled-bundles ":DISABLED-BUNDLES"))
         (attachment-directory
           (when attachment-directory
             (%runtime-resolve-pathname attachment-directory base :directory t)))
         (attachment-max-files
           (%runtime-integer-option attachment-max-files
                                    "Attachment max files" :minimum 1))
         (attachment-max-image-bytes
           (%runtime-integer-option attachment-max-image-bytes
                                    "Attachment max image bytes" :minimum 1))
         (attachment-max-file-bytes
           (%runtime-integer-option attachment-max-file-bytes
                                    "Attachment max file bytes" :minimum 1))
         (attachment-max-total-bytes
           (%runtime-integer-option attachment-max-total-bytes
                                    "Attachment max total bytes" :minimum 1))
         (skill-dirs (%runtime-normalize-directory-list
                      skill-directories base ":SKILL-DIRECTORIES"))
         (workflow-dirs (%runtime-normalize-directory-list
                         workflow-directories base ":WORKFLOW-DIRECTORIES"))
         (subagent-max-active
           (%runtime-integer-option subagent-max-active
                                    ":SUBAGENT-MAX-ACTIVE" :minimum 1))
         (subagent-max-depth
           (%runtime-integer-option subagent-max-depth
                                    ":SUBAGENT-MAX-DEPTH" :minimum 0))
         (subagent-session-directory
           (when subagent-session-directory
             (%runtime-resolve-pathname subagent-session-directory base :directory t)))
         (enabled (%runtime-normalize-tool-names enabled-tools ":ENABLED-TOOLS"))
         (disabled (%runtime-normalize-tool-names disabled-tools ":DISABLED-TOOLS"))
         (web-config (%runtime-normalize-web-config web))
         (terminal-config (%runtime-normalize-terminal-config terminal))
         (run-code-config (%runtime-normalize-run-code-config run-code))
         (worktree-config (%runtime-normalize-worktree-config worktrees))
         (context-window (%runtime-integer-option context-window "Context window" :minimum 1))
         (output-reserve (%runtime-integer-option output-reserve "Output reserve" :minimum 0))
         (pressure-threshold (%runtime-real-option pressure-threshold "Pressure threshold"))
         (critical-threshold (%runtime-real-option critical-threshold "Critical threshold"))
         (keep-recent-turns (%runtime-integer-option
                             keep-recent-turns "Keep recent turns" :minimum 0))
         (keep-recent-events (%runtime-integer-option
                              keep-recent-events "Keep recent events" :minimum 0))
         (prune-tool-results-p (%runtime-boolean
                                prune-tool-results-p ":PRUNE-TOOL-RESULTS"))
         (keep-recent-tool-results (%runtime-integer-option
                                    keep-recent-tool-results
                                    "Keep recent tool results" :minimum 0))
         (max-summary-chars (%runtime-integer-option
                             max-summary-chars "Max summary chars" :minimum 1))
         (spill-max-inline-bytes (%runtime-integer-option
                                  spill-max-inline-bytes
                                  "Spill max inline bytes" :minimum 1))
         (spill-preview-bytes (%runtime-integer-option
                               spill-preview-bytes "Spill preview bytes" :minimum 0))
         (spill-enabled-p (%runtime-boolean spill-enabled-p ":SPILL-ENABLED"))
         (artifact-directory
           (when artifact-directory
             (%runtime-resolve-pathname artifact-directory base :directory t))))
    (unless (%runtime-directory-inside-p directory root)
      (%runtime-invalid "Workspace directory ~A must be inside workspace root ~A."
                        (namestring directory) (namestring root)))
    (handler-case
        (progn
          (make-context-budget :context-window context-window
                               :output-reserve output-reserve
                               :pressure-threshold pressure-threshold
                               :critical-threshold critical-threshold)
          (make-compaction-policy :keep-recent-turns keep-recent-turns
                                  :keep-recent-events keep-recent-events
                                  :prune-tool-results-p prune-tool-results-p
                                  :keep-recent-tool-results keep-recent-tool-results
                                  :max-summary-chars max-summary-chars)
          (make-spill-policy :max-inline-bytes spill-max-inline-bytes
                             :preview-bytes spill-preview-bytes
                             :enabled-p spill-enabled-p))
      (invalid-runtime-config (condition) (error condition))
      (error (condition)
        (%runtime-invalid "Invalid context budget/policy configuration: ~A" condition)))
    (make-instance '<runtime-config>
                   :id id
                   :workspace-root root
                   :workspace-directory directory
                   :instruction-filenames normalized-filenames
                   :instruction-max-file-bytes max-file
                   :instruction-max-total-bytes max-total
                   :additional-roots additional
                   :sandbox-mode sandbox-mode
                   :approval-policy approval-policy
                   :allow-network-p allow-network-p
                   :mcp-servers mcp-configs
                   :lsp-servers lsp-configs
                   :bundles normalized-bundles
                   :disabled-bundles normalized-disabled-bundles
                   :attachment-directory attachment-directory
                   :attachment-max-files attachment-max-files
                   :attachment-max-image-bytes attachment-max-image-bytes
                   :attachment-max-file-bytes attachment-max-file-bytes
                   :attachment-max-total-bytes attachment-max-total-bytes
                   :skill-directories skill-dirs
                   :workflow-directories workflow-dirs
                   :subagent-max-active subagent-max-active
                   :subagent-max-depth subagent-max-depth
                   :subagent-session-directory subagent-session-directory
                   :enabled-tools enabled
                   :disabled-tools disabled
                   :web web-config
                   :terminal terminal-config
                   :run-code run-code-config
                   :worktrees worktree-config
                   :context-window context-window
                   :output-reserve output-reserve
                   :pressure-threshold pressure-threshold
                   :critical-threshold critical-threshold
                   :keep-recent-turns keep-recent-turns
                   :keep-recent-events keep-recent-events
                   :prune-tool-results-p prune-tool-results-p
                   :keep-recent-tool-results keep-recent-tool-results
                   :max-summary-chars max-summary-chars
                   :spill-max-inline-bytes spill-max-inline-bytes
                   :spill-preview-bytes spill-preview-bytes
                   :spill-enabled-p spill-enabled-p
                   :artifact-directory artifact-directory)))

(defun %runtime-context-args-from-plist (context-plist)
  (%runtime-validate-plist-keys context-plist +runtime-context-keys+
                                "Profile :CONTEXT")
  (let ((args '()))
    (flet ((maybe (key target &optional transform)
             (when (%runtime-plist-key-p context-plist key)
               (let ((value (getf context-plist key)))
                 (setf args (append args (list target (if transform
                                                          (funcall transform value)
                                                          value))))))))
      (maybe :context-window :context-window)
      (maybe :output-reserve :output-reserve)
      (maybe :pressure-threshold :pressure-threshold)
      (maybe :critical-threshold :critical-threshold)
      (maybe :keep-recent-turns :keep-recent-turns)
      (maybe :keep-recent-events :keep-recent-events)
      (maybe :prune-tool-results :prune-tool-results-p)
      (maybe :keep-recent-tool-results :keep-recent-tool-results)
      (maybe :max-summary-chars :max-summary-chars)
      (maybe :spill-max-inline-bytes :spill-max-inline-bytes)
      (maybe :spill-preview-bytes :spill-preview-bytes)
      (maybe :spill-enabled :spill-enabled-p)
      (maybe :artifact-directory :artifact-directory))
    args))

(defun runtime-config-from-profile-plist (plist &key (base-directory (uiop:getcwd))
                                                (id "default"))
  "Parse runtime-related keys from a validated profile PLIST into a <RUNTIME-CONFIG>."
  (unless (%runtime-proper-plist-p plist :allow-nil t)
    (%runtime-invalid "Profile must be a property list."))
  (let* ((context-plist (%runtime-value plist :context '()))
         (context-args (%runtime-context-args-from-plist context-plist))
         (base (%runtime-resolve-pathname base-directory base-directory :directory t))
         (args (list
                :id id
                :base-directory base
                :workspace-root (%runtime-value plist :workspace-root nil)
                :workspace-directory (%runtime-value plist :workspace-directory nil)
                :instruction-filenames
                (%runtime-value plist :instruction-files
                                '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
                :instruction-max-file-bytes
                (%runtime-value plist :instruction-max-file-bytes 16384)
                :instruction-max-total-bytes
                (%runtime-value plist :instruction-max-total-bytes 65536)
                :additional-roots (%runtime-value plist :additional-roots '())
                :sandbox-mode (%runtime-value plist :sandbox-mode :workspace-write)
                :approval-policy (%runtime-value plist :approval-policy :ask)
                :allow-network-p (%runtime-value plist :allow-network-p nil)
                :mcp-servers (%runtime-value plist :mcp-servers '())
                :lsp-servers (%runtime-value plist :lsp-servers '())
                :skill-directories (%runtime-value plist :skill-directories '())
                :workflow-directories (%runtime-value plist :workflow-directories '())
                :subagent-max-active (%runtime-value plist :subagent-max-active 4)
                :subagent-max-depth (%runtime-value plist :subagent-max-depth 2)
                :subagent-session-directory
                (%runtime-value plist :subagent-session-directory nil)
                :enabled-tools (%runtime-value plist :enabled-tools nil)
                :disabled-tools (%runtime-value plist :disabled-tools nil)
                :web (%runtime-value plist :web nil)
                :terminal (%runtime-value plist :terminal nil)
                :run-code (%runtime-value plist :run-code nil)
                :worktrees (%runtime-value plist :worktrees nil))))
      (when (%runtime-plist-key-p plist :bundles)
        (setf args (append args (list :bundles (getf plist :bundles)))))
      (when (%runtime-plist-key-p plist :disabled-bundles)
        (setf args (append args (list :disabled-bundles (getf plist :disabled-bundles)))))
      (dolist (key '(:attachment-directory :attachment-max-files
                     :attachment-max-image-bytes :attachment-max-file-bytes
                     :attachment-max-total-bytes))
        (when (%runtime-plist-key-p plist key)
          (setf args (append args (list key (getf plist key))))))
      (apply #'make-runtime-config (append args context-args))))

(defun runtime-config-with-permission-overrides (config &key
                                                          (sandbox-mode nil sandbox-mode-p)
                                                          (approval-policy nil approval-policy-p)
                                                          (add-directories '())
                                                          (allow-network-p nil allow-network-p-p))
  "Return a new <RUNTIME-CONFIG> based on CONFIG with permission overrides.

ADD-DIRECTORIES are appended to CONFIG's existing additional roots. Supplied
mode and policy values are validated by MAKE-RUNTIME-CONFIG."
  (check-type config <runtime-config>)
  (unless (or (null add-directories) (listp add-directories))
    (%runtime-invalid "Additional directories must be a list, got ~S." add-directories))
  (apply #'make-runtime-config
         (append
          (list
           :id (runtime-config-id config)
           :workspace-root (runtime-config-workspace-root config)
           :workspace-directory (runtime-config-workspace-directory config)
           :instruction-filenames (copy-list (runtime-config-instruction-filenames config))
           :instruction-max-file-bytes (runtime-config-instruction-max-file-bytes config)
           :instruction-max-total-bytes (runtime-config-instruction-max-total-bytes config)
           :additional-roots (append (copy-list (runtime-config-additional-roots config))
                                     (copy-list add-directories))
           :sandbox-mode (if sandbox-mode-p
                             sandbox-mode
                             (runtime-config-sandbox-mode config))
           :approval-policy (if approval-policy-p
                                 approval-policy
                                 (runtime-config-approval-policy config))
           :allow-network-p (if allow-network-p-p
                                allow-network-p
                                (runtime-config-allow-network-p config))
           :mcp-servers (copy-list (runtime-config-mcp-servers config))
           :lsp-servers (copy-list (runtime-config-lsp-servers config))
           :bundles (copy-list (runtime-config-bundles config))
           :disabled-bundles (copy-list (runtime-config-disabled-bundles config))
           :attachment-directory (runtime-config-attachment-directory config)
           :attachment-max-files (runtime-config-attachment-max-files config)
           :attachment-max-image-bytes (runtime-config-attachment-max-image-bytes config)
           :attachment-max-file-bytes (runtime-config-attachment-max-file-bytes config)
           :attachment-max-total-bytes (runtime-config-attachment-max-total-bytes config)
           :skill-directories (copy-list (runtime-config-skill-directories config))
           :workflow-directories (copy-list (runtime-config-workflow-directories config))
           :subagent-max-active (runtime-config-subagent-max-active config)
           :subagent-max-depth (runtime-config-subagent-max-depth config)
           :subagent-session-directory (runtime-config-subagent-session-directory config)
           :enabled-tools (copy-list (runtime-config-enabled-tools config))
           :disabled-tools (copy-list (runtime-config-disabled-tools config))
           :web (runtime-config-web config)
           :terminal (runtime-config-terminal config)
           :run-code (runtime-config-run-code config)
           :worktrees (runtime-config-worktrees config)
           :context-window (runtime-config-context-window config)
           :output-reserve (runtime-config-output-reserve config)
           :pressure-threshold (runtime-config-pressure-threshold config)
           :critical-threshold (runtime-config-critical-threshold config)
           :keep-recent-turns (runtime-config-keep-recent-turns config)
           :keep-recent-events (runtime-config-keep-recent-events config)
           :prune-tool-results-p (runtime-config-prune-tool-results-p config)
           :keep-recent-tool-results (runtime-config-keep-recent-tool-results config)
           :max-summary-chars (runtime-config-max-summary-chars config)
           :spill-max-inline-bytes (runtime-config-spill-max-inline-bytes config)
           :spill-preview-bytes (runtime-config-spill-preview-bytes config)
           :spill-enabled-p (runtime-config-spill-enabled-p config)
           :artifact-directory (runtime-config-artifact-directory config)
           :base-directory (runtime-config-workspace-root config))
          '())))

(defun runtime-config-effective-plist (config)
  "Return a sanitized, deterministic plist describing CONFIG."
  (check-type config <runtime-config>)
  (list
   :id (runtime-config-id config)
   :workspace-root (namestring (runtime-config-workspace-root config))
   :workspace-directory (namestring (runtime-config-workspace-directory config))
   :instruction-files (copy-list (runtime-config-instruction-filenames config))
   :instruction-max-file-bytes (runtime-config-instruction-max-file-bytes config)
   :instruction-max-total-bytes (runtime-config-instruction-max-total-bytes config)
   :additional-roots (mapcar #'namestring (runtime-config-additional-roots config))
   :sandbox-mode (runtime-config-sandbox-mode config)
   :approval-policy (runtime-config-approval-policy config)
   :allow-network-p (runtime-config-allow-network-p config)
   :enabled-tools (copy-list (runtime-config-enabled-tools config))
   :disabled-tools (copy-list (runtime-config-disabled-tools config))
   :web (web-config-effective-plist (runtime-config-web config))
   :terminal (terminal-config-effective-plist (runtime-config-terminal config))
   :run-code (run-code-config-effective-plist (runtime-config-run-code config))
   :worktrees (worktree-config-effective-plist (runtime-config-worktrees config))
   :skill-directories (mapcar #'namestring (runtime-config-skill-directories config))
   :workflow-directories
   (mapcar #'namestring (runtime-config-workflow-directories config))
   :orchestration
   (list :subagent-max-active (runtime-config-subagent-max-active config)
         :subagent-max-depth (runtime-config-subagent-max-depth config)
         :subagent-session-directory
         (and (runtime-config-subagent-session-directory config)
              (namestring (runtime-config-subagent-session-directory config))))
   :context (list
             :context-window (runtime-config-context-window config)
             :output-reserve (runtime-config-output-reserve config)
             :pressure-threshold (runtime-config-pressure-threshold config)
             :critical-threshold (runtime-config-critical-threshold config)
             :keep-recent-turns (runtime-config-keep-recent-turns config)
             :keep-recent-events (runtime-config-keep-recent-events config)
             :prune-tool-results (runtime-config-prune-tool-results-p config)
             :keep-recent-tool-results (runtime-config-keep-recent-tool-results config)
             :max-summary-chars (runtime-config-max-summary-chars config)
             :spill-max-inline-bytes (runtime-config-spill-max-inline-bytes config)
             :spill-preview-bytes (runtime-config-spill-preview-bytes config)
             :spill-enabled (runtime-config-spill-enabled-p config)
             :artifact-directory (and (runtime-config-artifact-directory config)
                                      (namestring (runtime-config-artifact-directory config))))
   :bundles (copy-list (runtime-config-bundles config))
   :disabled-bundles (copy-list (runtime-config-disabled-bundles config))
   :attachments
   (list :directory (and (runtime-config-attachment-directory config)
                         (namestring (runtime-config-attachment-directory config)))
         :max-files (runtime-config-attachment-max-files config)
         :max-image-bytes (runtime-config-attachment-max-image-bytes config)
         :max-file-bytes (runtime-config-attachment-max-file-bytes config)
         :max-total-bytes (runtime-config-attachment-max-total-bytes config))
   :mcp-servers
   (mapcar (lambda (server)
             (list :id (mcp-server-config-id server)
                   :transport (mcp-server-config-transport server)
                   :command (mcp-server-config-command server)
                   :arguments (copy-list (mcp-server-config-arguments server))
                   :working-directory (and (mcp-server-config-working-directory server)
                                           (namestring
                                            (mcp-server-config-working-directory server)))
                   :environment-keys
                   (mapcar (lambda (entry)
                             (if (symbolp (car entry))
                                 (symbol-name (car entry))
                                 (princ-to-string (car entry))))
                           (mcp-server-config-environment server))
                   :url (mcp-server-config-url server)
                   :header-names (mapcar #'car (mcp-server-config-headers server))
                   :timeout (mcp-server-config-timeout server)
                   :allow-tools (copy-list (mcp-server-config-allow-tools server))
                   :deny-tools (copy-list (mcp-server-config-deny-tools server))
                   :tool-loading-policy (mcp-server-config-tool-loading-policy server)
                   :auto-approve-read-only-p
                   (mcp-server-config-auto-approve-read-only-p server)
                   :require-approval-for-writes-p
                   (mcp-server-config-require-approval-for-writes-p server)
                   :authorization (copy-tree (mcp-server-config-authorization server))
                   :roots (mapcar (lambda (root) (getf root :uri))
                                  (mcp-server-config-roots server))
                   :sampling-policy (mcp-server-config-sampling-policy server)
                   :sampling-max-tokens (mcp-server-config-sampling-max-tokens server)
                   :elicitation-policy (mcp-server-config-elicitation-policy server)))
           (runtime-config-mcp-servers config))
   :lsp-servers
   (mapcar (lambda (server)
             (list :id (lsp-server-config-id server)
                   :command (lsp-server-config-command server)
                   :arguments (copy-list (lsp-server-config-arguments server))
                   :environment-keys
                   (mapcar (lambda (entry)
                             (if (symbolp (car entry))
                                 (symbol-name (car entry))
                                 (princ-to-string (car entry))))
                           (lsp-server-config-environment server))
                   :working-directory (and (lsp-server-config-working-directory server)
                                           (namestring
                                            (lsp-server-config-working-directory server)))
                   :language-id (lsp-server-config-language-id server)
                   :workspace-roots
                   (mapcar #'namestring (lsp-server-config-workspace-roots server))
                   :timeout (lsp-server-config-timeout server)))
           (runtime-config-lsp-servers config))))

(defun runtime-config-schema ()
  "Return a safe schema/description plist for profile runtime configuration."
  (list
   :top-level
   (list
    (list :key :workspace-root :type "directory path"
          :description "Workspace root used for instructions, sandbox, and containment.")
    (list :key :workspace-directory :type "directory path"
          :description "Instruction/working directory below the workspace root.")
    (list :key :additional-roots :type "list of directory paths"
          :description "Additional read-only roots allowed by sandbox policy.")
    (list :key :sandbox-mode :type ":read-only | :workspace-write | :danger-full-access"
          :description "Sandbox capability mode for the runtime executor.")
    (list :key :approval-policy :type ":ask | :never"
          :description "Approval policy for tool permissions requiring approval.")
    (list :key :allow-network-p :type "boolean"
          :description "Whether sandboxed child processes may use the network.")
    (list :key :mcp-servers :type "list of MCP server configuration plists"
          :description "Auto-started MCP servers and their tool filters/loading policy.")
    (list :key :lsp-servers :type "list of LSP server configuration plists"
          :description "Auto-started LSP servers and navigation tool installation.")
    (list :key :bundles :type "list of bundle names"
          :description "Enabled pluggable runtime capability bundles.")
    (list :key :disabled-bundles :type "list of bundle names"
          :description "Default bundles disabled for this runtime.")
    (list :key :attachment-directory :type "directory path or NIL" :default nil
          :description "File-backed local attachment store directory; NIL stores in memory.")
    (list :key :attachment-max-files :type "positive integer"
          :default +attachment-max-files+
          :description "Maximum number of multimodal attachments retained by the store.")
    (list :key :attachment-max-image-bytes :type "positive integer"
          :default +attachment-max-image-bytes+
          :description "Per-image attachment byte bound.")
    (list :key :attachment-max-file-bytes :type "positive integer"
          :default +attachment-max-file-bytes+
          :description "Per-file attachment byte bound.")
    (list :key :attachment-max-total-bytes :type "positive integer"
          :default +attachment-max-total-bytes+
          :description "Total attachment store byte bound.")
    (list :key :terminal :type "plist"
          :description "Persistent terminal session bounds, timeout, mode, and shell.")
    (list :key :run-code :type "plist"
          :description "External run_code language allowlist, source/output bounds, and timeout.")
    (list :key :worktrees :type "plist"
          :description "Git worktree directory, limits, and optional git executable.")
    (list :key :skill-directories :type "list of directory paths"
          :description "Directories containing skill.sexp descriptors.")
    (list :key :workflow-directories :type "list of directory paths"
          :description "Directories containing workflow.sexp descriptor subdirectories.")
    (list :key :subagent-max-active :type "positive integer" :default 4
          :description "Maximum concurrently active managed subagents.")
    (list :key :subagent-max-depth :type "non-negative integer" :default 2
          :description "Maximum managed subagent nesting depth.")
    (list :key :subagent-session-directory :type "directory path or NIL" :default nil
          :description "Durable session backend directory for managed subagent child sessions.")
    (list :key :enabled-tools :type "list of tool names"
          :description "When non-nil, only these tools remain registered.")
    (list :key :disabled-tools :type "list of tool names"
          :description "Tools removed after manager installation.")
    (list :key :web :type "plist"
          :description "Web fetch/search domain policy, bounds, and search backend settings.")
    (list :key :instruction-files :type "list of filenames"
          :description "Bound workspace instruction filenames; NIL disables loading.")
    (list :key :instruction-max-file-bytes :type "positive integer"
          :description "Per-file workspace instruction byte bound.")
    (list :key :instruction-max-total-bytes :type "positive integer"
          :description "Total workspace instruction byte bound.")
    (list :key :context :type "plist"
          :description "Token budget, compaction, spill, and artifact settings."))
   :context
   (list
    (list :key :context-window :type "positive integer" :default 8192)
    (list :key :output-reserve :type "non-negative integer" :default 0)
    (list :key :pressure-threshold :type "real in (0,1]" :default 0.75)
    (list :key :critical-threshold :type "real in [pressure,1]" :default 0.9)
    (list :key :keep-recent-turns :type "non-negative integer" :default 1)
    (list :key :keep-recent-events :type "non-negative integer" :default 4)
    (list :key :prune-tool-results :type "boolean" :default t)
    (list :key :keep-recent-tool-results :type "non-negative integer" :default 2)
    (list :key :max-summary-chars :type "positive integer" :default 4000)
    (list :key :spill-max-inline-bytes :type "positive integer" :default 2048)
    (list :key :spill-preview-bytes :type "non-negative integer" :default 256)
    (list :key :spill-enabled :type "boolean" :default t)
    (list :key :artifact-directory :type "directory path or NIL" :default nil))
   :web
   (list
    (list :key :enabled :type "boolean" :default t)
    (list :key :allowed-domains :type "list of domain strings" :default '())
    (list :key :denied-domains :type "list of domain strings" :default '())
    (list :key :max-redirects :type "integer in [0,10]" :default 3)
    (list :key :max-bytes :type "integer in [1,10485760]" :default 65536)
    (list :key :timeout :type "real in (0,300]" :default 15)
    (list :key :search-backend :type ":none | :tavily" :default :none)
    (list :key :search-endpoint :type "http(s) URL or NIL" :default nil)
    (list :key :search-api-key-env :type "environment variable name or NIL"
          :default nil)
    (list :key :allow-private-network-p :type "boolean" :default nil))
   :terminal
   (list
    (list :key :enabled :type "boolean" :default t)
    (list :key :max-sessions :type "integer in [1,64]" :default 4)
    (list :key :max-buffer-bytes :type "integer in [1024,16777216]"
          :default (* 256 1024))
    (list :key :max-output-bytes :type "integer in [1,2097152]" :default 65536)
    (list :key :default-timeout :type "real in (0,300]" :default 2.0)
    (list :key :default-mode :type ":auto | :pty | :pipe" :default :auto)
    (list :key :shell :type "absolute executable path or NIL" :default nil))
   :run-code
   (list
    (list :key :enabled :type "boolean" :default t)
    (list :key :max-source-bytes :type "integer in [1,1048576]" :default 65536)
    (list :key :timeout :type "real in (0,3600]" :default 30)
    (list :key :max-output-bytes :type "integer in [1,4194304]" :default 65536)
    (list :key :default-language :type "configured language name" :default :shell)
    (list :key :languages :type "list of language plists"
          :description "Each language plist supports :name :executable :arguments :extension."))
   :worktrees
   (list
    (list :key :enabled :type "boolean" :default t)
    (list :key :directory :type "safe relative path" :default ".lisp-harness/worktrees")
    (list :key :max-worktrees :type "integer in [1,64]" :default 8)
    (list :key :git-executable :type "absolute executable path or NIL" :default nil))
   :mcp-server
   (mapcar (lambda (key) (list :key key))
           +runtime-mcp-config-keys+)
   :lsp-server
   (mapcar (lambda (key) (list :key key))
           +runtime-lsp-config-keys+)))

(defun runtime-config-enabled-bundles (config)
  "Return CONFIG's enabled bundle ids in declared order."
  (check-type config <runtime-config>)
  (let ((disabled (runtime-config-disabled-bundles config)))
    (remove-if (lambda (bundle) (member bundle disabled :test #'eq))
               (copy-list (runtime-config-bundles config)))))

(defun runtime-config-bundle-enabled-p (config bundle-id)
  "Return true when BUNDLE-ID is enabled in CONFIG."
  (check-type config <runtime-config>)
  (let ((bundle (cond
                  ((keywordp bundle-id) bundle-id)
                  ((stringp bundle-id)
                   (intern (string-upcase (substitute #\- #\_ bundle-id)) :keyword))
                  ((symbolp bundle-id)
                   (intern (string-upcase
                            (substitute #\- #\_ (symbol-name bundle-id)))
                           :keyword))
                  (t nil))))
    (and bundle (member bundle (runtime-config-enabled-bundles config) :test #'eq) t)))
