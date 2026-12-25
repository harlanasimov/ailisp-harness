(in-package #:ailh-builtins)

(defun %builtin-definitions ()
  (append (builtin-filesystem-definitions)
          (builtin-image-definitions)
          (builtin-process-definitions)
          (builtin-advanced-definitions)
          (builtin-web-definitions)
          (builtin-interaction-definitions)))

(defun builtin-tool-definitions ()
  "Return fresh TOOL-DEFINITION descriptors for all built-in tools."
  (%builtin-definitions))

(defun builtin-tool-ids ()
  "Return the built-in tool ids in registration order."
  (mapcar #'tool-definition-id (%builtin-definitions)))

(defun %canonical-workspace-directory (value description)
  (unless (or (stringp value) (pathnamep value))
    (%builtin-error "~A must be a directory path, got ~S." description value))
  (let* ((directory (uiop:ensure-directory-pathname value))
         (true (handler-case (truename directory)
                 (error (condition)
                   (%builtin-error "Invalid ~A ~S: ~A" description value condition)))))
    (when (pathname-name true)
      (%builtin-error "~A is not a directory: ~S." description value))
    (uiop:ensure-directory-pathname true)))

(defun %default-shell-executable ()
  (loop for candidate in '("/bin/sh" "/bin/bash" "/usr/bin/sh" "/usr/bin/bash")
        for probe = (probe-file candidate)
        when (and probe (pathname-name (truename probe)))
          do (return (truename probe))
        finally (return nil)))

(defun %resolve-shell-executable (supplied)
  (if (null supplied)
      (%default-shell-executable)
      (let ((candidate (uiop:ensure-pathname supplied :defaults nil)))
        (unless candidate
          (%builtin-error "Shell executable must be a path, got ~S." supplied))
        (let ((probe (probe-file candidate)))
          (unless (and probe (pathname-name (truename probe)))
            (%builtin-error "Shell executable does not exist or is not a file: ~S."
                            supplied))
          (truename probe)))))

(defun %builtin-permission-for (tool-id read-roots write-roots shell-executable
                                workspace-root execution-runtime)
  (flet ((terminal-shell ()
           (let ((shell (and execution-runtime
                             (advanced-terminal-shell execution-runtime))))
             (if shell (list shell) '())))
         (git-executable ()
           (let ((git (and execution-runtime
                           (advanced-worktree-git-executable execution-runtime))))
             (if git (list git) '())))
         (code-executables ()
           (if execution-runtime
               (advanced-code-executables execution-runtime)
               '())))
    (case tool-id
      ((:read :glob :grep :read_image)
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :risk-level :low
                             :requires-approval-p nil))
      ((:write :edit :apply_patch)
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :filesystem-write-roots write-roots
                             :risk-level :medium
                             :requires-approval-p nil))
      (:bash
       (make-tool-permission :tool-id tool-id
                             :process-executables
                             (if shell-executable (list shell-executable) '())
                             :process-working-directories (list workspace-root)
                             :risk-level :high
                             :requires-approval-p t))
      ((:terminal_open :terminal_send)
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :process-executables (terminal-shell)
                             :process-working-directories (list workspace-root)
                             :risk-level :high
                             :requires-approval-p t))
      ((:terminal_read :terminal_close :terminal_list)
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :risk-level :low
                             :requires-approval-p nil))
      (:run_code
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :filesystem-write-roots write-roots
                             :process-executables (code-executables)
                             :process-working-directories (list workspace-root)
                             :risk-level :high
                             :requires-approval-p t))
      (:browser
       (make-tool-permission :tool-id tool-id
                             :risk-level :high
                             :requires-approval-p t))
      (:computer
       (make-tool-permission :tool-id tool-id
                             :risk-level :high
                             :requires-approval-p t))
      ((:worktree_create :worktree_remove)
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :filesystem-write-roots write-roots
                             :process-executables (git-executable)
                             :process-working-directories (list workspace-root)
                             :risk-level :high
                             :requires-approval-p t))
      ((:worktree_enter :worktree_exit)
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :risk-level :medium
                             :requires-approval-p nil))
      (:worktree_list
       (make-tool-permission :tool-id tool-id
                             :filesystem-read-roots read-roots
                             :risk-level :low
                             :requires-approval-p nil))
      ((:web_fetch :web_search :ask_user_question :read_artifact)
       (make-tool-permission :tool-id tool-id
                             :risk-level :low
                             :requires-approval-p nil))
      (otherwise
       (%builtin-error "No permission policy defined for built-in tool ~S." tool-id)))))

(defun %builtin-registration-entries
    (&key workspace-root workspace-directory
          (additional-roots '())
          content-store attachment-store execution-runtime
          (web-config (make-web-config))
          web-transport web-search-function shell-executable)
  (check-type web-config web-config)
  (let* ((workspace-root
           (%canonical-workspace-directory
            (or workspace-root workspace-directory)
            "Workspace root"))
         (workspace-directory
           (%canonical-workspace-directory
            (or workspace-directory workspace-root)
            "Workspace directory"))
         (effective-transport
           (or web-transport (make-curl-web-transport)))
         (shell (%resolve-shell-executable shell-executable))
         (read-roots (remove-duplicates
                      (append (list workspace-root)
                              (mapcar (lambda (root)
                                        (%canonical-workspace-directory
                                         root "Additional root"))
                                      additional-roots))
                      :test (lambda (left right)
                              (string= (namestring left) (namestring right)))))
         (write-roots (list workspace-root))
         (effective-execution execution-runtime)
         (workspace-provider
           (lambda (execution-context)
             (if effective-execution
                 (advanced-workspace-for
                  effective-execution execution-context workspace-directory)
                 workspace-directory)))
         (handlers (append (make-filesystem-handlers workspace-provider)
                           (make-image-handlers workspace-provider
                                                attachment-store)
                           (make-process-handlers workspace-provider shell)
                           (make-advanced-handlers workspace-provider
                                                   effective-execution)
                           (make-web-handlers web-config effective-transport
                                              web-search-function
                                              content-store)
                           (make-interaction-handlers content-store))))
    (unless (typep content-store 'content-store)
      (%builtin-error "Content store must satisfy CONTENT-STORE, got ~S."
                      content-store))
    (unless (typep attachment-store 'attachment-store)
      (%builtin-error "Attachment store must satisfy ATTACHMENT-STORE, got ~S."
                      attachment-store))
    (unless (typep effective-transport 'web-transport)
      (%builtin-error "Web transport must satisfy WEB-TRANSPORT, got ~S."
                      effective-transport))
    (loop for definition in (%builtin-definitions)
          for tool-id = (tool-definition-id definition)
          for handler = (getf handlers tool-id)
          do (unless handler
               (%builtin-error "Missing built-in handler for tool ~S." tool-id))
             collect (list :tool-id tool-id
                           :definition definition
                           :handler handler
                           :permission
                           (%builtin-permission-for
                            tool-id read-roots write-roots
                            shell workspace-root effective-execution)))))

(defun register-builtin-tools (registry executor
                               &key workspace-root workspace-directory
                                 (additional-roots '())
                                 content-store
                                 attachment-store
                                 execution-runtime
                                 (web-config (make-web-config))
                                 web-transport
                                 web-search-function
                                 shell-executable)
  "Register all built-in tools, handlers, and permissions in REGISTRY/EXECUTOR.

Only the assembled runtime or explicit standalone/test callers should call
this; CONTENT-STORE and ATTACHMENT-STORE must be supplied explicitly and no
fallback stores are created. Original tool definitions remain descriptive
metadata and all execution still flows through the centralized tool pipeline,
permissions, approval, and sandbox policy."
  (check-type registry ailh-tools:tool-registry)
  (check-type executor ailh-tools:tool-executor)
  (dolist (entry
           (%builtin-registration-entries
            :workspace-root workspace-root
            :workspace-directory workspace-directory
            :additional-roots additional-roots
            :content-store content-store
            :attachment-store attachment-store
            :execution-runtime execution-runtime
            :web-config web-config
            :web-transport web-transport
            :web-search-function web-search-function
            :shell-executable shell-executable)
           registry)
    (tool-registry-register registry (getf entry :definition))
    (tool-executor-register executor (getf entry :tool-id)
                            (getf entry :handler))
    (tool-executor-register-permission executor
                                       (getf entry :permission))))
