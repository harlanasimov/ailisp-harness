(in-package #:lisp-harness.execution)

;;; Workspace worktree manager and enter/exit state

(defun %directory-pathname-under-p (path root)
  (let ((target-directory (pathname-directory (pathname path)))
        (root-directory (pathname-directory (pathname root))))
    (and (listp target-directory)
         (listp root-directory)
         (eq (first target-directory) :absolute)
         (eq (first root-directory) :absolute)
         (>= (length target-directory) (length root-directory))
         (equal (subseq target-directory 0 (length root-directory))
                root-directory))))

(defun %deepest-existing-ancestor (path)
  (loop for directory = (pathname-directory (pathname path))
          then (butlast directory)
        while directory
        do (let* ((candidate (make-pathname :directory directory :name nil :type nil))
                  (probe (probe-file candidate)))
             (when probe
               (let ((true (truename probe)))
                 (return (if (null (pathname-name true))
                             (uiop:ensure-directory-pathname true)
                             (make-pathname :name nil :type nil :defaults true))))))
        finally (return nil)))

(defun %ensure-safe-relative-root (workspace-root relative-directory)
  (let* ((root (uiop:ensure-directory-pathname (truename workspace-root)))
         (parts (remove "" (uiop:split-string relative-directory
                                             :separator '(#\\ #\/))
                        :test #'string=))
         (relative (make-pathname :directory (append '(:relative) parts)
                                  :name nil :type nil))
         (target (uiop:ensure-directory-pathname
                  (merge-pathnames relative root))))
    (unless (%directory-pathname-under-p target root)
      (error 'worktree-error
             :reason (format nil "Worktree directory ~A escapes workspace root ~A."
                             relative-directory (namestring root))))
    (let ((ancestor (%deepest-existing-ancestor target)))
      (unless (and ancestor (%directory-pathname-under-p ancestor root))
        (error 'worktree-error
               :reason (format nil "Worktree directory ~A resolves outside workspace root ~A."
                               relative-directory (namestring root)))))
    (values root target)))

(defun %valid-branch-name-p (branch)
  (and (stringp branch) (plusp (length branch)) (<= (length branch) 128)
       (not (member (char branch 0) '(#\- #\/ #\.) :test #'char=))
       (not (search ".." branch))
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\- #\/ #\_ #\.) :test #'char=)))
              branch)))

(defclass <worktree-manager> ()
  ((workspace-root :initarg :workspace-root :reader worktree-manager-workspace-root)
   (config :initarg :config :reader %worktree-manager-config)
   (directory :initarg :directory :reader worktree-manager-directory)
   (entries :initform (make-hash-table :test #'equal)
            :reader %worktree-manager-entries)
   (active :initform (make-hash-table :test #'eq)
           :reader %worktree-manager-active)
   (lock :initform (%make-lock "worktree-manager")
         :reader %worktree-manager-lock)
   (closed-p :initform nil :accessor %worktree-manager-closed-p))
  (:documentation "Runtime-owned registry of workspace git worktrees and active enter/exit state."))

(defun make-worktree-manager (&key workspace-root (config (make-worktree-config)))
  "Create a <WORKTREE-MANAGER> rooted at WORKSPACE-ROOT."
  (check-type config <worktree-config>)
  (let* ((root (handler-case
                   (let* ((directory (uiop:ensure-directory-pathname workspace-root))
                          (true (truename directory)))
                     (when (pathname-name true)
                       (error 'worktree-error
                              :reason (format nil "Workspace root is not a directory: ~A"
                                              workspace-root)))
                     (uiop:ensure-directory-pathname true))
                 (worktree-error (condition) (error condition))
                 (error (condition)
                   (error 'worktree-error
                          :reason (format nil "Invalid workspace root ~A: ~A"
                                          workspace-root condition)))))
         (directory (multiple-value-bind (root-directory target)
                        (%ensure-safe-relative-root root
                                                    (worktree-config-directory config))
                      (declare (ignore root-directory))
                      target)))
    (make-instance '<worktree-manager>
                   :workspace-root root
                   :config config
                   :directory directory)))

(defun %worktree-agent-key (execution-context)
  (if execution-context
      (or (tool-execution-context-agent execution-context) :default)
      :default))

(defun %worktree-entry-copy (entry &key active-p)
  (list :name (getf entry :name)
        :path (getf entry :path)
        :branch (getf entry :branch)
        :created-at (getf entry :created-at)
        :active-p active-p))

(defun %worktree-sorted-entries (manager)
  (sort (loop for entry being the hash-values of (%worktree-manager-entries manager)
              collect entry)
        #'string< :key (lambda (entry) (getf entry :name))))

(defun %worktree-find-entry (manager name)
  (unless (and (stringp name) (%valid-name-string-p name))
    (error 'worktree-error
           :reason (format nil "Invalid worktree name ~S." name)))
  (or (gethash name (%worktree-manager-entries manager))
      (error 'worktree-not-found :name name)))

(defun %worktree-entry-directory (entry)
  (uiop:ensure-directory-pathname (getf entry :path)))

(defun %worktree-active-name (manager execution-context)
  (gethash (%worktree-agent-key execution-context)
           (%worktree-manager-active manager)))

(defun worktree-manager-active (manager &optional execution-context)
  "Return the active worktree plist for EXECUTION-CONTEXT's agent, or NIL."
  (check-type manager <worktree-manager>)
  (%with-terminal-lock ((%worktree-manager-lock manager))
    (let ((name (%worktree-active-name manager execution-context)))
      (when name
        (let ((entry (gethash name (%worktree-manager-entries manager))))
          (and entry (%worktree-entry-copy entry :active-p t)))))))

(defun worktree-manager-effective-directory (manager execution-context fallback)
  "Return the active worktree directory for EXECUTION-CONTEXT, or FALLBACK."
  (check-type manager <worktree-manager>)
  (or (let ((active (worktree-manager-active manager execution-context)))
        (let ((path (and active (getf active :path))))
          (when (and path (uiop:directory-exists-p path))
            (uiop:ensure-directory-pathname (truename path)))))
      (uiop:ensure-directory-pathname fallback)))

(defun worktree-manager-list (manager &key execution-context)
  "Return worktree entry plists with :ACTIVE-P for the current agent."
  (check-type manager <worktree-manager>)
  (%with-terminal-lock ((%worktree-manager-lock manager))
    (let ((active (%worktree-active-name manager execution-context)))
      (mapcar (lambda (entry)
                (%worktree-entry-copy entry
                                      :active-p (string= active (getf entry :name))))
              (%worktree-sorted-entries manager)))))

(defun %worktree-git (manager execution-context arguments description)
  (let ((git (worktree-config-git-executable (%worktree-manager-config manager))))
    (unless git
      (error 'worktree-error :reason "No git executable is available for worktree operations."))
    (unless (typep execution-context '<tool-execution-context>)
      (error 'worktree-error
             :reason "Worktree operations require an active tool execution context."))
    (let* ((result (run-tool-process execution-context
                                     (namestring git) arguments
                                     :directory (worktree-manager-workspace-root manager)
                                     :timeout 30
                                     :max-output-bytes 65536))
           (exit-code (tool-process-result-exit-code result))
           (stdout (tool-process-result-stdout result))
           (stderr (tool-process-result-stderr result)))
      (unless (zerop exit-code)
        (error 'worktree-error
               :reason (format nil "git ~A failed (exit ~D): ~A~@[~A~]"
                               description exit-code
                               (string-trim '(#\Space #\Tab #\Newline #\Return) stderr)
                               (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                           stdout)))
                                 (unless (zerop (length trimmed))
                                   (format nil " ~A" trimmed))))))
      result)))

(defun %worktree-manager-create-body (manager execution-context name &key branch)
  "Create a git worktree under MANAGER's worktree directory and return its plist."
  (check-type manager <worktree-manager>)
  (check-type execution-context <tool-execution-context>)
  (when (%worktree-manager-closed-p manager)
    (error 'worktree-error :reason "Worktree manager is closed."))
  (unless (worktree-config-enabled-p (%worktree-manager-config manager))
    (error 'worktree-error :reason "Worktree tools are disabled by configuration."))
  (unless (and (stringp name) (%valid-name-string-p name))
    (error 'worktree-error :reason (format nil "Invalid worktree name ~S." name)))
  (when (and branch (not (%valid-branch-name-p branch)))
    (error 'worktree-error :reason (format nil "Invalid worktree branch name ~S." branch)))
  (unless (probe-file (merge-pathnames ".git" (worktree-manager-workspace-root manager)))
    (error 'worktree-error
           :reason (format nil "Workspace ~A is not a git repository (missing .git)."
                           (namestring (worktree-manager-workspace-root manager)))))
  (let ((target (uiop:ensure-directory-pathname
                 (merge-pathnames (format nil "~A/" name)
                                  (uiop:ensure-directory-pathname
                                   (worktree-manager-directory manager))))))
    (unless (%directory-pathname-under-p target
                                         (worktree-manager-workspace-root manager))
      (error 'worktree-error :reason "Worktree path escapes workspace root."))
    (when (probe-file target)
      (error 'worktree-error :reason (format nil "Worktree path already exists: ~A"
                                             (namestring target))))
    (%with-terminal-lock ((%worktree-manager-lock manager))
      (when (>= (hash-table-count (%worktree-manager-entries manager))
                (worktree-config-max-worktrees (%worktree-manager-config manager)))
        (error 'worktree-error
               :reason (format nil "Worktree limit ~D reached."
                               (worktree-config-max-worktrees
                                (%worktree-manager-config manager)))))
      (when (gethash name (%worktree-manager-entries manager))
        (error 'worktree-error
               :reason (format nil "Worktree ~S already exists." name))))
    (ensure-directories-exist (uiop:ensure-directory-pathname
                               (worktree-manager-directory manager)))
    (let ((canonical-parent (uiop:ensure-directory-pathname
                             (truename (worktree-manager-directory manager)))))
      (unless (%directory-pathname-under-p canonical-parent
                                           (worktree-manager-workspace-root manager))
        (error 'worktree-error
               :reason "Worktree directory resolves outside workspace root.")))
    (let* ((target-string (string-right-trim "/" (namestring target)))
           (arguments (if branch
                          (list "worktree" "add" "-b" branch target-string)
                          (list "worktree" "add" "--detach" target-string))))
      (%worktree-git manager execution-context arguments
                     (format nil "worktree add ~A" name)))
    (unless (uiop:directory-exists-p target)
      (error 'worktree-error
             :reason (format nil "git worktree add did not create ~A." (namestring target))))
    (let ((entry (list :name name
                       :path (string-right-trim "/" (namestring target))
                       :branch branch
                       :created-at (platform-universal-time))))
      (%with-terminal-lock ((%worktree-manager-lock manager))
        (setf (gethash name (%worktree-manager-entries manager)) entry))
      (%worktree-entry-copy entry :active-p nil))))

(defun %worktree-manager-enter-body (manager execution-context name)
  "Make worktree NAME active for EXECUTION-CONTEXT's agent."
  (check-type manager <worktree-manager>)
  (check-type execution-context <tool-execution-context>)
  (when (%worktree-manager-closed-p manager)
    (error 'worktree-error :reason "Worktree manager is closed."))
  (unless (worktree-config-enabled-p (%worktree-manager-config manager))
    (error 'worktree-error :reason "Worktree tools are disabled by configuration."))
  (%with-terminal-lock ((%worktree-manager-lock manager))
    (let ((entry (%worktree-find-entry manager name)))
      (unless (uiop:directory-exists-p (getf entry :path))
        (error 'worktree-error
               :reason (format nil "Worktree directory no longer exists: ~A"
                               (getf entry :path))))
      (setf (gethash (%worktree-agent-key execution-context)
                     (%worktree-manager-active manager))
            name)
      (%worktree-entry-copy entry :active-p t))))

(defun %worktree-manager-exit-body (manager execution-context)
  "Clear the active worktree for EXECUTION-CONTEXT's agent."
  (check-type manager <worktree-manager>)
  (check-type execution-context <tool-execution-context>)
  (%with-terminal-lock ((%worktree-manager-lock manager))
    (let ((key (%worktree-agent-key execution-context)))
      (unless (gethash key (%worktree-manager-active manager))
        (error 'worktree-error :reason "No active worktree to exit."))
      (remhash key (%worktree-manager-active manager))
      (list :active-p nil
            :workspace-directory (namestring
                                  (worktree-manager-workspace-root manager))))))

(defun %worktree-manager-remove-body (manager execution-context name)
  "Remove worktree NAME via git worktree remove --force."
  (check-type manager <worktree-manager>)
  (check-type execution-context <tool-execution-context>)
  (when (%worktree-manager-closed-p manager)
    (error 'worktree-error :reason "Worktree manager is closed."))
  (unless (worktree-config-enabled-p (%worktree-manager-config manager))
    (error 'worktree-error :reason "Worktree tools are disabled by configuration."))
  (let ((entry (%with-terminal-lock ((%worktree-manager-lock manager))
                 (%worktree-find-entry manager name))))
    (%worktree-git manager execution-context
                   (list "worktree" "remove" "--force" (getf entry :path))
                   (format nil "worktree remove ~A" name))
    (%with-terminal-lock ((%worktree-manager-lock manager))
      (remhash name (%worktree-manager-entries manager))
      (let ((key (%worktree-agent-key execution-context)))
        (when (equal (gethash key (%worktree-manager-active manager)) name)
          (remhash key (%worktree-manager-active manager)))))
    (list :name name :path (getf entry :path) :removed-p t
          :workspace-directory (namestring
                                (worktree-manager-workspace-root manager)))))

(defun worktree-manager-summary (manager)
  (check-type manager <worktree-manager>)
  (list :config (worktree-config-effective-plist (%worktree-manager-config manager))
        :workspace-root (namestring (worktree-manager-workspace-root manager))
        :directory (namestring (worktree-manager-directory manager))
        :worktrees (worktree-manager-list manager)
        :closed-p (%worktree-manager-closed-p manager)))

(defun worktree-manager-git-executable (manager)
  "Return MANAGER's canonical git executable pathname, or NIL."
  (check-type manager <worktree-manager>)
  (worktree-config-git-executable (%worktree-manager-config manager)))


;;; Telemetry-instrumented worktree facade operations

(defun %worktree-telemetry-attributes (operation &key name branch)
  (append (list :execution.kind "worktree"
                :execution.operation operation)
          (when name (list :worktree.name name))
          (when branch (list :worktree.branch branch))))

(defun worktree-manager-create (manager execution-context name &key branch)
  (call-with-telemetry-span
   "execution.worktree.create" :execution
   (lambda ()
     (prog1 (%worktree-manager-create-body manager execution-context name
                                            :branch branch)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "create"))))
   :attributes (%worktree-telemetry-attributes "create" :name name
                                               :branch branch)))

(defun worktree-manager-enter (manager execution-context name)
  (call-with-telemetry-span
   "execution.worktree.enter" :execution
   (lambda ()
     (prog1 (%worktree-manager-enter-body manager execution-context name)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "enter"))))
   :attributes (%worktree-telemetry-attributes "enter" :name name)))

(defun worktree-manager-exit (manager execution-context)
  (call-with-telemetry-span
   "execution.worktree.exit" :execution
   (lambda ()
     (prog1 (%worktree-manager-exit-body manager execution-context)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "exit"))))
   :attributes (%worktree-telemetry-attributes "exit")))

(defun worktree-manager-remove (manager execution-context name)
  (call-with-telemetry-span
   "execution.worktree.remove" :execution
   (lambda ()
     (prog1 (%worktree-manager-remove-body manager execution-context name)
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "remove"))))
   :attributes (%worktree-telemetry-attributes "remove" :name name)))
