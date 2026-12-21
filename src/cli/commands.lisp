(in-package #:lisp-harness.cli)

;;; Default slash/human commands wired to the CLI session state

(defclass <cli-command-state> ()
  ((host :initarg :host :reader cli-command-state-host)
   (profile :initarg :profile :reader cli-command-state-profile)
   (agent-id :initarg :agent-id :initform "cli-agent" :accessor cli-command-state-agent-id)
   (session-id :initarg :session-id :initform nil :accessor cli-command-state-session-id)
   (provider-id :initarg :provider-id :initform nil :accessor cli-command-state-provider-id)
   (model :initarg :model :initform nil :accessor cli-command-state-model)
   (permission-mode :initarg :permission-mode :initform nil
                    :accessor cli-command-state-permission-mode)
   (approval-policy :initarg :approval-policy :initform nil
                    :accessor cli-command-state-approval-policy)))

(defun make-cli-command-state (&key host profile agent-id session-id
                                    provider-id model permission-mode approval-policy)
  (make-instance '<cli-command-state>
                 :host host
                 :profile profile
                 :agent-id agent-id
                 :session-id session-id
                 :provider-id provider-id
                 :model model
                 :permission-mode permission-mode
                 :approval-policy approval-policy))

(defun %command-result (output &key (action :none) session-id model)
  (append (list :output (or output "")
                :action action)
          (when session-id (list :session-id session-id))
          (when model (list :model model))))

(defun %cli-runtime-for-state (state)
  (let ((profile (cli-command-state-profile state)))
    (and profile (headless-profile-runtime profile))))

(defun install-cli-human-commands (host state)
  "Install the default slash commands on HOST using mutable STATE.

Handlers do not add model messages; they return UI-neutral action plists.
STATE is a <CLI-COMMAND-STATE> shared with the interactive CLI loop."
  (check-type host <control-host>)
  (check-type state <cli-command-state>)
  (flet ((register (name description usage handler)
           (control-host-register-human-command
            host name
            :description description
            :usage usage
            :source "cli"
            :handler handler)))
    (register
     "help" "List available human commands."
     "/help"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let ((lines '()))
         (dolist (entry (human-command-descriptions
                         (control-host-human-command-registry host)))
           (push (format nil "/~A — ~A~@[  (~A)~]"
                         (getf entry :name)
                         (getf entry :description)
                         (getf entry :usage))
                 lines))
         (%command-result
          (format nil "Available commands:~%~{~A~%~}" (nreverse lines))))))
    (register
     "session" "Show the current session, model, and agent summary."
     "/session"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let* ((session-id (cli-command-state-session-id state))
              (detail (when session-id
                        (handler-case (control-host-session-detail host session-id)
                          (error () nil)))))
         (%command-result
          (format nil "Session: ~A~%Provider: ~A~%Model: ~A~%Agent: ~A~@[~%Events: ~D~]"
                  (or session-id "(none)")
                  (or (cli-command-state-provider-id state) "(none)")
                  (or (cli-command-state-model state) "(none)")
                  (cli-command-state-agent-id state)
                  (getf detail :event-count))))))
    (register
     "resume" "Switch the chat to an existing durable session id."
     "/resume SESSION-ID"
     (lambda (arguments context)
       (declare (ignore context))
       (let ((id (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (cond
           ((zerop (length id))
            (%command-result "Usage: /resume SESSION-ID"))
           ((string= id (or (cli-command-state-session-id state) ""))
            (%command-result (format nil "Already in session ~A." id)))
           (t
            (handler-case
                (let ((detail (control-host-session-detail host id)))
                  (declare (ignore detail))
                  (setf (cli-command-state-session-id state) id)
                  (%command-result (format nil "Switching to session ~A." id)
                                   :action :resume
                                   :session-id id))
              (error (condition)
                (%command-result
                 (format nil "Cannot resume session ~A: ~A" id condition)))))))))
    (register
     "model" "Show or change the model for subsequent prompts."
     "/model [MODEL]"
     (lambda (arguments context)
       (declare (ignore context))
       (let ((requested (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (cond
           ((zerop (length requested))
            (%command-result
             (format nil "Model: ~A~%Provider: ~A"
                     (or (cli-command-state-model state) "(none)")
                     (or (cli-command-state-provider-id state) "(none)"))))
           (t
            (setf (cli-command-state-model state) requested)
            (%command-result (format nil "Model set to ~A (applies to the next prompt)." requested)
                             :action :model
                             :model requested))))))
    (register
     "permissions" "Show effective permission, sandbox, and approval settings."
     "/permissions"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let* ((runtime (%cli-runtime-for-state state))
              (effective (and runtime (runtime-effective-config runtime))))
         (if effective
             (%command-result
              (format nil "Permission mode: ~A~%Approval policy: ~A~%Allow network: ~A~%Workspace root: ~A~%Additional roots: ~A"
                      (getf effective :sandbox-mode)
                      (getf effective :approval-policy)
                      (getf effective :allow-network-p)
                      (getf effective :workspace-root)
                      (getf effective :additional-roots)))
             (%command-result "No runtime configuration is available.")))))
    (register
     "skills" "List skills discovered by the runtime."
     "/skills"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let* ((runtime (%cli-runtime-for-state state))
              (skills (and runtime (getf (runtime-diagnostics runtime) :skills))))
         (%command-result
          (if skills
              (format nil "Skills: ~{~A~^, ~}" skills)
              "Skills: none")))))
    (register
     "compact" "Compact the current session context on demand."
     "/compact"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let ((result (control-host-compact-agent
                      host (cli-command-state-agent-id state)
                      :reason "Manual /compact command.")))
         (%command-result
          (if (getf result :compacted-p)
              (format nil "Compacted context: strategy=~A tokens=~A->~A"
                      (getf result :strategy)
                      (getf result :tokens-before)
                      (getf result :tokens-after))
              (format nil "Compaction not applied: ~A"
                      (or (getf result :reason "no eligible context region"))))))))
    (register
     "quit" "Exit the interactive chat."
     "/quit"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (%command-result "" :action :quit))))
  (control-host-human-command-registry host))
