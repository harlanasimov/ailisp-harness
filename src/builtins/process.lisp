(in-package #:lisp-harness.builtins)

(defparameter +builtin-max-shell-output-bytes+ 1048576)

(defun %tool-bash-definition ()
  (make-tool-definition
   :id :bash
   :description
   "Run one non-interactive shell command in the workspace. Uses a clean explicit environment (LANG=C unless :ENVIRONMENT is supplied), an authorized working directory, a timeout, cooperative cancellation, process-tree cleanup, and the active sandbox policy. Returns exit code, stdout, and stderr."
   :parameters
   (list (make-tool-parameter :name :command :type 'string :required-p t
                              :description "Shell command string passed to /bin/sh -c.")
         (make-tool-parameter :name :working-directory :type '(or null string)
                              :default nil
                              :description "Working directory relative to the workspace directory (defaults to workspace directory).")
         (make-tool-parameter :name :timeout :type '(or null real)
                              :default nil
                              :description "Optional timeout in seconds; the stricter of tool, executor, and requested timeout applies.")
         (make-tool-parameter :name :environment :type '(or null list)
                              :default nil
                              :description "Optional object/plist or alist of environment variables. The parent environment is never inherited.")
         (make-tool-parameter :name :max-output-bytes :type '(integer 1)
                              :default 65536
                              :description "Maximum stdout and stderr bytes returned per stream (capped at 1048576)."))
   :output-type 'string
   :timeout 120
   :host-mode :process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun builtin-process-definitions ()
  (list (%tool-bash-definition)))

(defun %min-nil-timeout (left right)
  (cond ((null left) right)
        ((null right) left)
        (t (min left right))))

(defun %format-process-result (result)
  (let ((exit-code (tool-process-result-exit-code result))
        (stdout (tool-process-result-stdout result))
        (stderr (tool-process-result-stderr result))
        (stdout-truncated (tool-process-result-stdout-truncated-p result))
        (stderr-truncated (tool-process-result-stderr-truncated-p result)))
    (with-output-to-string (output)
      (format output "exit_code: ~D~%stdout:~%" exit-code)
      (write-string stdout output)
      (unless (or (zerop (length stdout))
                  (char= (char stdout (1- (length stdout))) #\Newline))
        (write-char #\Newline output))
      (when stdout-truncated
        (format output "[stdout truncated]~%"))
      (format output "stderr:~%")
      (write-string stderr output)
      (unless (or (zerop (length stderr))
                  (char= (char stderr (1- (length stderr))) #\Newline))
        (write-char #\Newline output))
      (when stderr-truncated
        (format output "[stderr truncated]~%")))))

(defun make-bash-handler (workspace-directory shell-executable)
  (lambda (arguments execution-context)
    (unless shell-executable
      (%builtin-error "No shell executable is available on this host."))
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (command (getf arguments :command))
           (requested-directory (getf arguments :working-directory))
           (directory (if requested-directory
                          (%resolve-workspace-path workspace-directory
                                                   requested-directory)
                          (uiop:ensure-directory-pathname workspace-directory)))
           (requested-timeout (getf arguments :timeout))
           (effective-timeout
             (%min-nil-timeout requested-timeout
                               (tool-execution-context-timeout execution-context)))
           (environment (%normalize-environment-argument
                         (getf arguments :environment)))
           (max-output (min (getf arguments :max-output-bytes)
                            +builtin-max-shell-output-bytes+)))
      (when (and requested-timeout (not (plusp requested-timeout)))
        (%builtin-error "Shell timeout must be positive, got ~S." requested-timeout))
      (let ((result
              (run-tool-process execution-context
                                (namestring shell-executable)
                                (list "-c" command)
                                :directory directory
                                :environment environment
                                :timeout effective-timeout
                                :max-output-bytes max-output)))
        (%format-process-result result)))))

(defun make-process-handlers (workspace-directory shell-executable)
  (list :bash (make-bash-handler workspace-directory shell-executable)))
