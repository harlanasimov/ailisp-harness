(in-package #:ailh-execution-adapters)

(define-condition execution-error (advanced-execution-error)
  ((reason :initarg :reason :reader execution-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (execution-error-reason condition))))
  (:documentation "Base condition for advanced execution facilities."))

(define-condition invalid-execution-config (execution-error)
  ()
  (:documentation "Signaled when terminal/run-code/worktree configuration is invalid."))

(define-condition terminal-error (execution-error advanced-terminal-error)
  ()
  (:documentation "Base condition for persistent terminal/PTY sessions."))

(define-condition terminal-not-found (terminal-error)
  ((session-id :initarg :session-id :initform nil
               :reader terminal-not-found-session-id))
  (:report (lambda (condition stream)
             (format stream "Unknown terminal session: ~A"
                     (or (terminal-not-found-session-id condition) "(unknown)"))))
  (:documentation "Signaled for an unknown terminal session id."))

(define-condition terminal-limit-exceeded (terminal-error)
  ()
  (:documentation "Signaled when the active terminal session limit is reached."))

(define-condition terminal-unavailable (terminal-error)
  ()
  (:documentation "Signaled when the host cannot provide the requested terminal mode."))

(define-condition terminal-closed (terminal-error)
  ()
  (:documentation "Signaled when writing to or reading a closed terminal session."))

(define-condition code-execution-error (execution-error advanced-code-execution-error)
  ()
  (:documentation "Signaled for run_code configuration or execution-boundary failures."))

(define-condition browser-adapter-error (execution-error advanced-browser-adapter-error)
  ()
  (:documentation "Base condition for browser adapter failures."))

(define-condition browser-adapter-unavailable (browser-adapter-error)
  ()
  (:documentation "Signaled when no usable browser adapter is configured."))

(define-condition computer-use-adapter-error (execution-error advanced-computer-use-adapter-error)
  ()
  (:documentation "Base condition for computer-use adapter failures."))

(define-condition computer-use-adapter-unavailable (computer-use-adapter-error)
  ()
  (:documentation "Signaled when no usable computer-use adapter is configured."))

(define-condition worktree-error (execution-error advanced-worktree-error)
  ()
  (:documentation "Base condition for workspace worktree operations."))

(define-condition worktree-not-found (worktree-error)
  ((name :initarg :name :initform nil :reader worktree-not-found-name))
  (:report (lambda (condition stream)
             (format stream "Unknown worktree: ~A"
                     (or (worktree-not-found-name condition) "(unknown)"))))
  (:documentation "Signaled for an unknown worktree name."))
