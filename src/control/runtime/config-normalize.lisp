(in-package #:ailh-runtime)

;;; Runtime configuration for profile v2 and programmatic assembly

(defparameter +runtime-profile-keys+
  (config-schema-domain-keys (default-config-schema-registry) :runtime)
  "Profile keys consumed by the default runtime assembly.")

(defparameter +runtime-context-keys+
  (config-schema-domain-keys (default-config-schema-registry) :runtime-context)
  "Allowed keys in the profile :CONTEXT runtime section.")

(defparameter +runtime-mcp-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :mcp-server))

(defparameter +runtime-lsp-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :lsp-server))

(defparameter +runtime-web-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :web))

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

(defun %runtime-validate-domain-plist (plist domain description)
  (validate-config-plist
   (default-config-schema-registry) domain plist
   :error-function #'%runtime-invalid
   :description description
   :validate-children t))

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
    ((typep item 'mcp-server-config) item)
    ((not (listp item))
     (%runtime-invalid "MCP server configuration must be a plist, got ~S." item))
    (t
     (%runtime-validate-domain-plist item :mcp-server "MCP server configuration")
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
    ((typep item 'lsp-server-config) item)
    ((not (listp item))
     (%runtime-invalid "LSP server configuration must be a plist, got ~S." item))
    (t
     (%runtime-validate-domain-plist item :lsp-server "LSP server configuration")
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
        (let ((id (if (typep config 'mcp-server-config)
                      (mcp-server-config-id config)
                      (lsp-server-config-id config))))
          (when (nth-value 1 (gethash id ids))
            (%runtime-invalid "Duplicate ~A server id ~S." description id))
          (setf (gethash id ids) t))
        (push config configs)))))

(defun %runtime-normalize-web-config (value)
  (cond
    ((null value) (make-web-config))
    ((typep value 'web-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :web "Profile :WEB")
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
     (%runtime-invalid "Profile :WEB must be a plist or WEB-CONFIG, got ~S." value))))

(defun %runtime-normalize-terminal-config (value)
  (cond
    ((null value) (make-terminal-config))
    ((typep value 'terminal-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :terminal "Profile :TERMINAL")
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
     (%runtime-invalid "Profile :TERMINAL must be a plist or TERMINAL-CONFIG, got ~S."
                       value))))

(defun %runtime-normalize-code-language (entry)
  (unless (and (listp entry) (evenp (length entry)))
    (%runtime-invalid "Profile :RUN-CODE language must be a plist, got ~S." entry))
  (%runtime-validate-domain-plist entry :run-code-language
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
    ((typep value 'run-code-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :run-code "Profile :RUN-CODE")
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
     (%runtime-invalid "Profile :RUN-CODE must be a plist or RUN-CODE-CONFIG, got ~S."
                       value))))

(defun %runtime-normalize-worktree-config (value)
  (cond
    ((null value) (make-worktree-config))
    ((typep value 'worktree-config) value)
    ((listp value)
     (%runtime-validate-domain-plist value :worktree "Profile :WORKTREES")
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
     (%runtime-invalid "Profile :WORKTREES must be a plist or WORKTREE-CONFIG, got ~S."
                       value))))

