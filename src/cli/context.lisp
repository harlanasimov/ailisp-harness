(in-package #:ailh-cli)

;;; Explicit CLI execution context and session state (no global mutable state)

(defconstant +exit-ok+ 0)
(defconstant +exit-error+ 1)
(defconstant +exit-usage+ 2)
(defconstant +exit-not-found+ 3)
(defconstant +exit-config+ 4)

(defclass cli-context ()
  ((options :initarg :options :initform nil :accessor cli-context-options)
   (profile-override :initarg :profile-override :initform nil
                     :reader cli-context-profile-override)
   (input :initarg :input :reader cli-context-input)
   (output :initarg :output :reader cli-context-output)
   (error-output :initarg :error-output :reader cli-context-error-output)
   (owned-runtimes :initarg :owned-runtimes :initform nil
                   :accessor cli-context-owned-runtimes)
   (owned-hosts :initarg :owned-hosts :initform nil
                :accessor cli-context-owned-hosts)
   (track-runtimes-p :initarg :track-runtimes-p :initform t
                     :reader cli-context-track-runtimes-p)
   (interactive-p :initarg :interactive-p :initform nil
                  :reader cli-context-interactive-p)
   (tty-p :initarg :tty-p :initform nil :reader cli-context-tty-p)
   (on-event :initarg :on-event :initform nil :reader cli-context-on-event)
   (workspace-root :initarg :workspace-root :initform nil
                    :accessor cli-context-workspace-root)
   (json-mode-p :initarg :json-mode-p :initform nil
                :reader cli-context-json-mode-p))
  (:documentation "Explicit execution context for one CLI invocation."))

(defun make-cli-context (&key options profile-override input output error-output
                              owned-runtimes owned-hosts (track-runtimes-p t)
                              interactive-p tty-p on-event workspace-root
                              json-mode-p)
  "Create a CLI execution context with the given options."
  (make-instance 'cli-context
                 :options options
                 :profile-override profile-override
                 :input input
                 :output output
                 :error-output error-output
                 :owned-runtimes owned-runtimes
                 :owned-hosts owned-hosts
                 :track-runtimes-p track-runtimes-p
                 :interactive-p interactive-p
                 :tty-p tty-p
                 :on-event on-event
                 :json-mode-p json-mode-p
                 :workspace-root workspace-root))

(defun %resolve-cli-profile (context options)
  (let ((supplied-profile (cli-context-profile-override context)))
    (multiple-value-bind (profile owned-runtime)
        (resolve-service-profile options supplied-profile)
      (when (and owned-runtime context (cli-context-track-runtimes-p context))
        (pushnew owned-runtime (cli-context-owned-runtimes context) :test #'eq))
      (let ((host (headless-profile-bootstrap-host profile))
            (supplied-host (and supplied-profile
                                (headless-profile-bootstrap-host
                                 supplied-profile))))
        (when (and context host
                   (or (null supplied-profile)
                       (not (eq host supplied-host))))
          (pushnew host (cli-context-owned-hosts context) :test #'eq)))
      profile)))

(defun %make-cli-service (context profile &key require-auth)
  (let ((token (or (getf (cli-context-options context) :auth-token)
                   (uiop:getenv "AILISP_HARNESS_CONTROL_TOKEN"))))
    (make-profile-application-service profile
                                      :require-auth require-auth
                                      :auth-token token)))

(defclass cli-session ()
  ((context :initarg :context :reader cli-session-context)
   (profile :initarg :profile :reader cli-session-profile)
   (service :initarg :service :reader cli-session-service)
   (agent-id :initarg :agent-id :initform "cli-agent" :accessor cli-session-agent-id)
   (run-id :initarg :run-id :initform nil :accessor cli-session-run-id)
   (session-id :initarg :session-id :initform nil :accessor cli-session-session-id)
   (renderer :initarg :renderer :initform nil :accessor cli-session-renderer)
   (cancel-state :initarg :cancel-state :initform nil
                 :reader cli-session-cancel-state))
  (:documentation "Explicit state for one interactive or one-shot CLI agent session."))

(defun make-cli-session (&key context profile service agent-id run-id
                              session-id renderer cancel-state)
  "Create a CLI session wrapper around a durable session handle."
  (make-instance 'cli-session
                 :context context
                 :profile profile
                 :service service
                 :agent-id (or agent-id "cli-agent")
                 :run-id run-id
                 :session-id session-id
                 :renderer renderer
                 :cancel-state cancel-state))
