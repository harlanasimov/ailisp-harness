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
                    :accessor cli-command-state-approval-policy)
   (attachments :initarg :attachments :initform nil
                :accessor cli-command-state-attachments)))

(defun make-cli-command-state (&key host profile agent-id session-id
                                    provider-id model permission-mode approval-policy
                                    attachments)
  (make-instance '<cli-command-state>
                 :host host
                 :profile profile
                 :agent-id agent-id
                 :session-id session-id
                 :provider-id provider-id
                 :model model
                 :permission-mode permission-mode
                 :approval-policy approval-policy
                 :attachments (copy-list attachments)))


(defun cli-format-model-report (report)
  "Format a RUNTIME-MODEL-REPORT plist as human-readable text without secrets."
  (when report
    (let* ((summary (getf report :summary))
           (capability (getf report :model-capability))
           (context (getf report :context))
           (capabilities (getf report :capabilities)))
      (with-output-to-string (stream)
        (format stream "Provider: ~A~%Model: ~A~%Registered providers: ~{~A~^, ~}~%"
                (or (getf report :provider-id) "(none)")
                (or (getf report :model) "(none)")
                (or (getf report :registered-providers) '()))
        (when (getf report :provider-found-p)
          (format stream "Credential available: ~A~%"
                  (if (getf report :credential-available-p) "yes" "no")))
        (when summary
          (format stream "Provider kind: ~A~@[~%Base URL: ~A~]~@[~%Endpoint: ~A~]~@[~%Reasoning effort: ~A~]~%"
                  (getf summary :kind)
                  (getf summary :base-url)
                  (getf summary :endpoint)
                  (getf summary :reasoning-effort)))
        (when context
          (format stream "Context: configured=~A model=~A effective=~A output-reserve=~A pressure=~A critical=~A~%"
                  (getf context :configured-window)
                  (or (getf context :model-context-window) "unknown")
                  (getf context :effective-window)
                  (getf context :output-reserve)
                  (getf context :pressure-threshold)
                  (getf context :critical-threshold)))
        (if capability
            (format stream "Capabilities (~A): streaming=~A tools=~A reasoning=~A images=~A files=~A max-output=~A~%"
                    (getf capability :model)
                    (if (getf capability :supports-streaming-p) "yes" "no")
                    (if (getf capability :supports-tools-p) "yes" "no")
                    (if (getf capability :supports-reasoning-p) "yes" "no")
                    (if (getf capability :supports-images-p) "yes" "no")
                    (if (getf capability :supports-files-p) "yes" "no")
                    (or (getf capability :max-output-tokens) "unknown"))
            (format stream "Capabilities: no catalog entry for model~%"))
        (when capabilities
          (format stream "Catalog models: ~{~A~^, ~}~%"
                  (mapcar (lambda (entry) (getf entry :model)) capabilities)))))))

(defun cli-format-context-report (context-report &key model-report prompt-report session-report)
  "Format agent context, prompt, instruction, and session usage visibility."
  (with-output-to-string (stream)
    (when model-report
      (write-string (cli-format-model-report model-report) stream))
    (when context-report
      (let ((budget (getf context-report :budget))
            (pressure (getf context-report :pressure))
            (policy (getf context-report :compaction-policy)))
        (format stream "Estimated tokens: ~A~%Context pressure: ~A~%Compaction count: ~A~%"
                (or (getf context-report :estimated-tokens) "unknown")
                (if pressure
                    (format nil "~,3F" pressure)
                    "unknown")
                (or (getf context-report :compaction-count) 0))
        (when budget
          (format stream "Budget: window=~A output-reserve=~A pressure-threshold=~A critical-threshold=~A~%"
                  (getf budget :context-window)
                  (getf budget :output-reserve)
                  (getf budget :pressure-threshold)
                  (getf budget :critical-threshold)))
        (when policy
          (format stream "Compaction policy: keep-turns=~A keep-events=~A prune-tool-results=~A max-summary-chars=~A~%"
                  (getf policy :keep-recent-turns)
                  (getf policy :keep-recent-events)
                  (getf policy :prune-tool-results-p)
                  (getf policy :max-summary-chars)))
        (when (getf context-report :last-compaction)
          (format stream "Last compaction: ~S~%" (getf context-report :last-compaction)))
        (when (getf context-report :usage-anchors)
          (format stream "Usage anchors: ~S~%" (getf context-report :usage-anchors)))))
    (when session-report
      (format stream "Session: ~A~@[ title=~A~]~%Session events: ~A~%Session token usage: ~S~%Session compaction state: ~S~%"
              (or (getf session-report :id) "(none)")
              (getf session-report :title)
              (or (getf session-report :event-count) 0)
              (getf session-report :token-usage)
              (getf session-report :compaction-state))
      (when (getf session-report :estimated-tokens)
        (format stream "Session estimated tokens: ~A~%Session pressure: ~S~%"
                (getf session-report :estimated-tokens)
                (getf session-report :pressure))))
    (when prompt-report
      (let ((chain (getf prompt-report :instruction-chain)))
        (format stream "Prompt digest: ~A~%Prompt sections (~D): ~{~A~^, ~}~%"
                (getf prompt-report :digest)
                (or (getf prompt-report :section-count) 0)
                (mapcar (lambda (entry) (getf entry :name))
                        (getf prompt-report :sections)))
        (format stream "Workspace root: ~A~%Workspace directory: ~A~%Instruction files: ~{~A~^, ~}~%"
                (getf prompt-report :workspace-root)
                (getf prompt-report :workspace-directory)
                (getf prompt-report :instruction-filenames))
        (if chain
            (progn
              (format stream "Instruction chain digest: ~A truncated=~A~%"
                      (getf chain :digest)
                      (if (getf chain :truncated-p) "yes" "no"))
              (format stream "Instruction sources (~D):~%"
                      (or (getf chain :instruction-count) 0))
              (dolist (instruction (getf chain :instructions))
                (format stream "  - ~A (~A bytes, digest=~A, truncated=~A)~%"
                        (getf instruction :path)
                        (or (getf instruction :size) 0)
                        (getf instruction :digest)
                        (if (getf instruction :truncated-p) "yes" "no"))
                (when (getf instruction :content)
                  (format stream "    content:~%~A~%" (getf instruction :content)))))
            (format stream "Instruction sources: none~%"))
        (when (getf prompt-report :instruction-error)
          (format stream "Instruction error: ~A~%"
                  (getf prompt-report :instruction-error)))
        (when (getf prompt-report :prompt-text)
          (format stream "Prompt text:~%~A~%" (getf prompt-report :prompt-text)))))))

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
     "model" "Show provider/model diagnostics or change the model for subsequent prompts."
     "/model [MODEL]"
     (lambda (arguments context)
       (declare (ignore context))
       (let ((requested (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (cond
           ((zerop (length requested))
            (let* ((runtime (%cli-runtime-for-state state))
                   (report (and runtime
                                (runtime-model-report
                                 runtime
                                 :provider-id (cli-command-state-provider-id state)
                                 :model (cli-command-state-model state)))))
              (%command-result
               (if report
                   (cli-format-model-report report)
                   (format nil "Model: ~A~%Provider: ~A"
                           (or (cli-command-state-model state) "(none)")
                           (or (cli-command-state-provider-id state) "(none)"))))))
           (t
            (setf (cli-command-state-model state) requested)
            (%command-result (format nil "Model set to ~A (applies to the next prompt)." requested)
                             :action :model
                             :model requested))))))
    (register
     "context" "Show token usage, context pressure, compaction state, prompt sections, and instructions."
     "/context"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let* ((runtime (%cli-runtime-for-state state))
              (agent-id (cli-command-state-agent-id state))
              (agent-context (handler-case
                                 (control-host-agent-context host agent-id)
                               (error () nil)))
              (model-report (and runtime
                                 (runtime-model-report
                                  runtime
                                  :provider-id (cli-command-state-provider-id state)
                                  :model (cli-command-state-model state))))
              (prompt-report (and runtime (runtime-prompt-report runtime))))
         (%command-result
          (cli-format-context-report agent-context
                                     :model-report model-report
                                     :prompt-report prompt-report
                                     :session-report (getf agent-context :session))))))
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
