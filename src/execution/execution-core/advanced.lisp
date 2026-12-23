(in-package #:ailh-execution-core)

;;; Advanced execution adapter port

(define-condition advanced-execution-error (harness-error)
  ()
  (:documentation "Base condition for failures reported through the advanced execution adapter port."))

(define-condition advanced-terminal-error (advanced-execution-error)
  ()
  (:documentation "Signaled when a persistent terminal operation fails."))

(define-condition advanced-code-execution-error (advanced-execution-error)
  ()
  (:documentation "Signaled when a sandboxed run_code operation fails."))

(define-condition advanced-browser-adapter-error (advanced-execution-error)
  ()
  (:documentation "Signaled when a browser adapter operation fails."))

(define-condition advanced-computer-use-adapter-error (advanced-execution-error)
  ()
  (:documentation "Signaled when a computer-use adapter operation fails."))

(define-condition advanced-worktree-error (advanced-execution-error)
  ()
  (:documentation "Signaled when a workspace worktree operation fails."))

(defgeneric advanced-terminal-shell (execution)
  (:documentation "Return the configured terminal shell executable for EXECUTION."))

(defgeneric advanced-code-executables (execution)
  (:documentation "Return configured run_code language executables for EXECUTION."))

(defgeneric advanced-worktree-git-executable (execution)
  (:documentation "Return the git executable used for worktree operations in EXECUTION."))

(defgeneric advanced-workspace-for (execution execution-context fallback)
  (:documentation "Resolve EXECUTION's active workspace directory for EXECUTION-CONTEXT, falling back to FALLBACK."))

(defgeneric advanced-terminal-open (execution execution-context &key working-directory mode)
  (:documentation "Open a persistent terminal session through EXECUTION."))

(defgeneric advanced-terminal-send (execution execution-context session-id input
                                   &key newline wait-ms)
  (:documentation "Send INPUT to terminal SESSION-ID through EXECUTION."))

(defgeneric advanced-terminal-read (execution execution-context session-id &key wait-ms)
  (:documentation "Read buffered terminal output from SESSION-ID through EXECUTION."))

(defgeneric advanced-terminal-close (execution session-id &key execution-context)
  (:documentation "Close terminal SESSION-ID through EXECUTION."))

(defgeneric advanced-terminal-list (execution)
  (:documentation "List active terminal sessions managed by EXECUTION."))

(defgeneric advanced-run-code (execution execution-context workspace directory arguments)
  (:documentation "Execute run_code ARGUMENTS in EXECUTION, using WORKSPACE and DIRECTORY."))

(defgeneric advanced-browser-action (execution action
                                     &key session-id url selector text execution-context)
  (:documentation "Execute browser adapter ACTION through EXECUTION."))

(defgeneric advanced-computer-action (execution action
                                      &key x y button text key execution-context)
  (:documentation "Execute computer-use adapter ACTION through EXECUTION."))

(defgeneric advanced-worktree-create (execution execution-context name &key branch)
  (:documentation "Create worktree NAME through EXECUTION."))

(defgeneric advanced-worktree-enter (execution execution-context name)
  (:documentation "Enter worktree NAME through EXECUTION."))

(defgeneric advanced-worktree-exit (execution execution-context)
  (:documentation "Exit the active worktree through EXECUTION."))

(defgeneric advanced-worktree-list (execution &key execution-context)
  (:documentation "List managed worktrees for EXECUTION."))

(defgeneric advanced-worktree-active (execution execution-context)
  (:documentation "Return the active worktree for EXECUTION-CONTEXT through EXECUTION."))

(defgeneric advanced-worktree-remove (execution execution-context name)
  (:documentation "Remove worktree NAME through EXECUTION."))
