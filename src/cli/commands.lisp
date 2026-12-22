(in-package #:ailh-cli)

;;; Default slash/human commands wired to the CLI session state

(defclass cli-command-state ()
  ((service :initarg :service :initform nil :accessor cli-command-state-service)
   (host :initarg :host :initform nil :accessor cli-command-state-host)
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
                :accessor cli-command-state-attachments)
   (images :initarg :images :initform nil
           :accessor cli-command-state-images)
   (files :initarg :files :initform nil
          :accessor cli-command-state-files))
  (:documentation "Mutable state for one headless interactive CLI command session."))

(defun make-cli-command-state (&key host service profile agent-id session-id
                                    provider-id model permission-mode approval-policy
                                    attachments images files)
  "Create an empty CLI command state."
  (let* ((effective-service (or service
                                (and host (ensure-application-service host))))
         (effective-host (or host
                             (and effective-service
                                  (application-service-host effective-service)))))
    (make-instance 'cli-command-state
                 :service effective-service
                 :host effective-host
                 :profile profile
                 :agent-id agent-id
                 :session-id session-id
                 :provider-id provider-id
                 :model model
                 :permission-mode permission-mode
                 :approval-policy approval-policy
                 :attachments (copy-list attachments)
                 :images (copy-list images)
                 :files (copy-list files))))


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
                  (getf summary :reasoning-effort))
          (when (getf summary :targets)
            (format stream "Model route targets: ~{~{~A~^/~}~^ -> ~}~%Fallback on: ~{~A~^, ~}~%"
                    (mapcar (lambda (target)
                              (let ((model (getf target :model)))
                                (if model
                                    (list (getf target :provider-id) model)
                                    (list (getf target :provider-id)))))
                            (getf summary :targets))
                    (getf summary :fallback-on))))
        (when context
          (format stream "Context: configured=~A model=~A effective=~A output-reserve=~A pressure=~A critical=~A~%"
                  (getf context :configured-window)
                  (or (getf context :model-context-window) "unknown")
                  (getf context :effective-window)
                  (getf context :output-reserve)
                  (getf context :pressure-threshold)
                  (getf context :critical-threshold)))
        (if capability
            (format stream "Capabilities (~A): streaming=~A streaming-v2=~A tools=~A tool-choice=~A parallel-tools=~A reasoning=~A images=~A files=~A system-prompt=~A temperature=~A max-tokens=~A max-output=~A~%"
                    (getf capability :model)
                    (if (getf capability :supports-streaming-p) "yes" "no")
                    (if (getf capability :supports-streaming-v2-p) "yes" "no")
                    (if (getf capability :supports-tools-p) "yes" "no")
                    (if (getf capability :supports-tool-choice-p) "yes" "no")
                    (if (getf capability :supports-parallel-tool-calls-p) "yes" "no")
                    (if (getf capability :supports-reasoning-p) "yes" "no")
                    (if (getf capability :supports-images-p) "yes" "no")
                    (if (getf capability :supports-files-p) "yes" "no")
                    (if (getf capability :supports-system-prompt-p) "yes" "no")
                    (if (getf capability :supports-temperature-p) "yes" "no")
                    (if (getf capability :supports-max-tokens-p) "yes" "no")
                    (or (getf capability :max-output-tokens) "unknown"))
            (format stream "Capabilities: no catalog entry for model~%"))
        (when (getf report :provider-catalog)
          (let ((features (getf (getf report :provider-catalog) :features)))
            (when features
              (format stream "Provider features: ~{~A~^, ~}~%" features))))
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

(defun %command-state-service (state)
  (or (cli-command-state-service state)
      (ensure-application-service (cli-command-state-host state))))

(defun %command-state-orchestration-report (state)
  (getf (application-service-orchestration (%command-state-service state)
                                           :agent-id (cli-command-state-agent-id state)
                                           :session-id (cli-command-state-session-id state))
        :runtime))

(defun install-cli-human-commands (host state)
  "Install the default slash commands on HOST (host or service) using mutable STATE.

Handlers do not add model messages; they return UI-neutral action plists.
STATE is a CLI-COMMAND-STATE shared with the interactive CLI loop."
  (let ((service (ensure-application-service host)))
  (check-type state cli-command-state)
  (flet ((register (name description usage handler)
           (application-service-register-human-command
            service name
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
                         (application-service-human-command-registry service)))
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
                        (handler-case (application-service-session-detail service session-id)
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
                (let ((detail (application-service-session-detail service id)))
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
            (let ((report (application-service-runtime-model-report
                           service
                           :provider-id (cli-command-state-provider-id state)
                           :model (cli-command-state-model state))))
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
       (let* ((agent-id (cli-command-state-agent-id state))
              (agent-context (handler-case
                                 (application-service-agent-context service agent-id)
                               (error () nil)))
              (model-report (application-service-runtime-model-report
                             service
                             :provider-id (cli-command-state-provider-id state)
                             :model (cli-command-state-model state)))
              (prompt-report (application-service-runtime-prompt-report service)))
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
       (let ((effective (application-service-runtime-effective-config service)))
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
       (let ((skills (getf (application-service-runtime-diagnostics service) :skills)))
         (%command-result
          (if skills
              (format nil "Skills: ~{~A~^, ~}" skills)
              "Skills: none")))))
    (register
     "compact" "Compact the current session context on demand."
     "/compact"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let ((result (application-service-compact-agent
                      service (cli-command-state-agent-id state)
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
       (%command-result "" :action :quit)))
  (install-orchestration-commands service state)
  (application-service-human-command-registry service))))

;;; M23 orchestration visibility and slash commands

(defun cli-format-orchestration-report (report)
  "Format ORCHESTRATION-RUNTIME-REPORT for terminal users."
  (if (null report)
      "No orchestration runtime is available."
      (with-output-to-string (stream)
        (let* ((skills (getf report :skills))
               (workflows (getf report :workflows))
               (subagents (getf report :subagents))
               (jobs (getf report :jobs)))
          (format stream "Skills: ~{~A~^, ~}~@[ (revision ~D)~]~%"
                  (or (getf skills :ids) '())
                  (getf skills :revision))
          (format stream "Skill layers: ~{~A~^, ~}~%"
                  (mapcar (lambda (layer)
                            (format nil "~A(~A)@~A"
                                    (getf layer :name)
                                    (getf layer :priority)
                                    (getf layer :directory)))
                          (getf skills :layers)))
          (format stream "Workflows: ~{~A~^, ~}~%"
                  (or (getf workflows :ids) '()))
          (when subagents
            (format stream "Subagents: active=~D/~D max-depth=~D providers=~{~A~^, ~}~%"
                    (or (getf subagents :active-count) 0)
                    (or (getf subagents :max-active) 0)
                    (or (getf subagents :max-depth) 0)
                    (or (getf subagents :providers) '())))
          (format stream "Runtime job templates: ~{~A~^, ~}~%"
                  (or jobs '()))))))

(defun cli-format-orchestration-state (result)
  "Format CONTROL-HOST-ORCHESTRATION output as a readable summary."
  (let* ((runtime (getf result :runtime))
         (state (getf result :state)))
    (with-output-to-string (stream)
      (format stream "Agent: ~A  Session: ~A~%"
              (or (getf result :agent-id) "(none)")
              (or (getf result :session-id) "(none)"))
      (when runtime
        (write-string (cli-format-orchestration-report runtime) stream))
      (if (null state)
          (format stream "Session orchestration: (no session state)~%")
          (progn
            (let ((goal (getf state :goal))
                  (plan (getf state :plan-mode))
                  (todos (getf state :todos))
                  (tasks (getf state :tasks))
                  (jobs (getf state :jobs))
                  (workflows (getf state :workflow-runs))
                  (subagents (getf state :subagents))
                  (catalog (getf state :skill-catalog)))
              (format stream "Plan mode: ~A~@[ reason=~A~]~%"
                      (if (and plan (getf plan :enabled-p)) "on" "off")
                      (and plan (getf plan :reason)))
              (format stream "Goal: ~@[~A [~A] ~A~]~@[ summary=~A~]~%"
                      (and goal (getf goal :id))
                      (and goal (getf goal :status))
                      (or (and goal (getf goal :text)) "(none)")
                      (and goal (getf goal :summary)))
              (format stream "Todos (~D):~%" (length todos))
              (dolist (todo todos)
                (format stream "  - [~A] ~A~@[ (id=~A)~]~%"
                        (getf todo :status) (getf todo :content) (getf todo :id)))
              (format stream "Tasks (~D):~%" (length tasks))
              (dolist (task tasks)
                (format stream "  - ~A [~A] rev=~A owner=~A blocked-by=~{~A~^,~}~@[ title=~A~]~%"
                        (getf task :id) (getf task :status) (getf task :revision)
                        (or (getf task :owner) "-")
                        (getf task :blocked-by)
                        (getf task :title)))
              (format stream "Jobs (~D):~%" (length jobs))
              (dolist (job jobs)
                (format stream "  - ~A [~A] kind=~A~@[ result=~A~]~@[ error=~A~]~%"
                        (getf job :id) (getf job :status) (getf job :kind)
                        (getf job :result-summary) (getf job :error)))
              (format stream "Workflow runs (~D):~%" (length workflows))
              (dolist (run workflows)
                (format stream "  - ~A/~A [~A] next-step=~A steps=~D~%"
                        (getf run :workflow-id) (getf run :run-id)
                        (getf run :status) (getf run :next-step-index)
                        (length (getf run :step-results))))
              (format stream "Subagents (~D):~%" (length subagents))
              (dolist (subagent subagents)
                (format stream "  - ~A [~A] session=~A provider=~A depth=~A~@[ output=~A~]~%"
                        (getf subagent :name) (getf subagent :status)
                        (getf subagent :session-id) (getf subagent :provider-id)
                        (getf subagent :depth)
                        (getf subagent :output-preview)))
              (when catalog
                (format stream "Injected skill catalog: revision=~A skills=~{~A~^, ~}~%"
                        (getf catalog :revision)
                        (getf catalog :skill-ids)))))))))

(defun %command-state-orchestration (state)
  (application-service-orchestration
   (%command-state-service state)
   :agent-id (cli-command-state-agent-id state)
   :session-id (cli-command-state-session-id state)))

(defun %command-agent-event-log (state)
  (application-service-agent-event-log
   (%command-state-service state)
   (cli-command-state-agent-id state)))

(defun install-orchestration-commands (host state)
  "Install M23 orchestration slash commands on HOST (host or service) using STATE."
  (let ((service (ensure-application-service host)))
  (flet ((register (name description usage handler)
           (application-service-register-human-command
            service name
            :description description
            :usage usage
            :source "cli-orchestration"
            :handler handler)))
    (register
     "skill" "List/load skills or reload the layered skill catalog."
     "/skill [ID|reload]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((report (%command-state-orchestration-report state))
              (trimmed (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (cond
           ((zerop (length trimmed))
            (%command-result
             (format nil "~{~A~^, ~}"
                     (or (getf (getf report :skills) :ids)
                         '()))))
           ((string-equal trimmed "reload")
            (let ((result (application-service-reload-skills
                           service :agent-id (cli-command-state-agent-id state))))
              (%command-result
               (format nil "Skill catalog reloaded: ~{~A~^, ~}"
                       (or (getf (getf (getf result :runtime) :skills) :ids)
                           '())))))
           (t
            (handler-case
                (%command-result (application-service-skill-text service trimmed))
              (error (condition)
                (%command-result (format nil "Cannot load skill ~A: ~A"
                                         trimmed condition)))))))))
    (register
     "orchestration" "Show plan, goal, todos, tasks, jobs, workflows, subagents, and skills."
     "/orchestration"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (%command-result
        (cli-format-orchestration-state (%command-state-orchestration state)))))
    (register
     "plan" "Show or toggle soft plan mode."
     "/plan [enter|exit|show]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((agent-id (cli-command-state-agent-id state))
              (action (string-downcase
                       (string-trim '(#\Space #\Tab #\Return) (or arguments "")))))
         (cond
           ((string= action "enter")
            (application-service-enter-plan-mode
             service agent-id :reason "Slash command /plan enter.")
            (%command-result "Plan mode entered."))
           ((string= action "exit")
            (application-service-exit-plan-mode
             service agent-id :summary "Slash command /plan exit.")
            (%command-result "Plan mode exited."))
           (t
            (let ((mode (application-service-plan-mode service agent-id)))
              (%command-result
               (format nil "Plan mode: ~A~@[ reason=~A~]~@[ summary=~A~]"
                       (if (and mode (getf mode :enabled-p)) "on" "off")
                       (and mode (getf mode :reason))
                       (and mode (getf mode :summary))))))))))
    (register
     "todos" "Show or replace the durable todo list."
     "/todos [add TEXT]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((agent-id (cli-command-state-agent-id state))
              (args (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (when (and (plusp (length args))
                    (<= 4 (length args))
                    (string-equal (subseq args 0 4) "add "))
           (let* ((text (string-trim '(#\Space #\Tab) (subseq args 4)))
                  (existing (application-service-todos service agent-id)))
             (application-service-write-todos
              service agent-id
              (append existing
                      (list (application-service-make-todo-item text :status :pending))))))
         (let ((todos (application-service-todos service agent-id)))
           (%command-result
            (if (null todos)
                "(no todos)"
                (with-output-to-string (stream)
                  (dolist (todo todos)
                    (format stream "[~A] ~A~%" (getf todo :status)
                            (getf todo :content))))))))))
    (register
     "goal" "Show, set, complete, continue, or cancel the session goal."
     "/goal [TEXT|complete [SUMMARY]|continue [REASON]|cancel [REASON]|show]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((agent-id (cli-command-state-agent-id state))
              (args (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (handler-case
             (cond
               ((or (zerop (length args)) (string-equal args "show"))
                (%command-result
                 (let ((goal (application-service-session-goal service agent-id)))
                   (if (null goal)
                       "(no goal)"
                       (format nil "Goal ~A [~A] continuations=~D text=~A~@[ summary=~A~]"
                               (getf goal :id) (getf goal :status)
                               (or (getf goal :continuations) 0)
                               (getf goal :text) (getf goal :summary))))))
               ((string-equal args "complete")
                (%command-result
                 (format nil "Goal completed: ~A"
                         (getf (application-service-complete-session-goal
                                service agent-id :summary "Slash command.")
                               :id))))
               ((string-equal args "continue")
                (%command-result
                 (format nil "Goal continued: continuations=~D"
                         (getf (application-service-continue-session-goal
                                service agent-id :reason "Slash command.")
                               :continuations))))
               ((string-equal args "cancel")
                (%command-result
                 (format nil "Goal cancelled: ~A"
                         (getf (application-service-cancel-session-goal
                                service agent-id :reason "Slash command.")
                               :id))))
               (t
                (%command-result
                 (format nil "Goal set: ~A"
                         (getf (application-service-set-session-goal
                                service agent-id args)
                               :text)))))
           (error (condition)
             (%command-result (format nil "Goal command failed: ~A" condition)))))))
    (register
     "tasks" "Show the durable task DAG."
     "/tasks"
     (lambda (arguments context)
       (declare (ignore arguments context))
       (let ((tasks (getf (getf (%command-state-orchestration state) :state) :tasks)))
         (%command-result
          (if (null tasks)
              "(no tasks)"
              (with-output-to-string (stream)
                (dolist (task tasks)
                  (format stream "~A [~A] rev=~A owner=~A blocked-by=~{~A~^,~} title=~A~%"
                          (getf task :id) (getf task :status)
                          (getf task :revision) (or (getf task :owner) "-")
                          (getf task :blocked-by) (getf task :title)))))))))
    (register
     "jobs" "List durable background jobs or run one job."
     "/jobs [run ID]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((args (string-trim '(#\Space #\Tab #\Return) (or arguments ""))))
         (if (and (>= (length args) 4) (string-equal (subseq args 0 4) "run "))
             (let* ((id (string-trim '(#\Space #\Tab) (subseq args 4))))
               (multiple-value-bind (job status)
                   (application-service-run-orchestration-job
                    service (cli-command-state-agent-id state) id)
                 (%command-result
                  (if (null job)
                      (format nil "Unknown job ~A." id)
                      (format nil "Job ~A [~A]." id status)))))
             (let ((jobs (getf (getf (%command-state-orchestration state) :state) :jobs)))
               (%command-result
                (if (null jobs)
                    "(no jobs)"
                    (with-output-to-string (stream)
                      (dolist (job jobs)
                        (format stream "~A [~A] kind=~A~@[ result=~A~]~@[ error=~A~]~%"
                                (getf job :id) (getf job :status)
                                (getf job :kind) (getf job :result-summary)
                                (getf job :error)))))))))))
    (register
     "subagents" "List managed subagents or cancel/interrupt one."
     "/subagents [cancel ID|interrupt ID]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((args (string-trim '(#\Space #\Tab #\Return) (or arguments "")))
              (words (loop for start = 0 then (1+ end)
                           for end = (position #\Space args :start start)
                           while start
                           collect (subseq args start end)
                           while end)))
         (cond
           ((and (second words) (string-equal (first words) "cancel"))
            (let ((result (application-service-cancel-subagent
                           service (second words))))
              (%command-result
               (format nil "Subagent ~A cancel requested (status=~A)."
                       (second words) (getf result :handle-status)))))
           ((and (second words) (string-equal (first words) "interrupt"))
            (let ((result (application-service-cancel-subagent
                           service (second words) :interrupt t)))
              (%command-result
               (format nil "Subagent ~A interrupt requested (status=~A)."
                       (second words) (getf result :handle-status)))))
           (t
            (let ((handles (application-service-orchestration-subagents service)))
              (%command-result
               (if (null handles)
                   "(no subagents)"
                   (with-output-to-string (stream)
                     (dolist (handle handles)
                       (format stream "~A [~A] session=~A provider=~A depth=~A~@[ parent=~A~]~%"
                               (getf handle :name) (getf handle :status)
                               (getf handle :session-id) (getf handle :provider-id)
                               (getf handle :depth) (getf handle :parent-name))))))))))))
    (register
     "workflow" "List, run, resume, or inspect durable workflows."
     "/workflow [list|run ID [INPUT]|resume ID RUN-ID|status [RUN-ID]]"
     (lambda (arguments context)
       (declare (ignore context))
       (let* ((report (%command-state-orchestration-report state))
              (args (string-trim '(#\Space #\Tab #\Return) (or arguments "")))
              (words (loop for start = 0 then (1+ end)
                           for end = (position #\Space args :start start)
                           while start
                           collect (subseq args start end)
                           while end)))
         (handler-case
             (cond
               ((or (null words) (string-equal (first words) "list"))
                (let ((workflows (getf (getf report :workflows)
                                       :definitions)))
                  (%command-result
                   (if (null workflows)
                       "(no workflows)"
                       (with-output-to-string (stream)
                         (dolist (workflow workflows)
                           (format stream "~A (~D steps)~@[ — ~A~]~%"
                                   (getf workflow :id)
                                   (getf workflow :step-count)
                                   (getf workflow :description))))))))
               ((string-equal (first words) "run")
                (let ((id (second words))
                      (input (format nil "~{~A~^ ~}" (cddr words))))
                  (if (null id)
                      (%command-result "Usage: /workflow run ID [INPUT]")
                      (let* ((result (application-service-run-workflow
                                      service id
                                      :input input
                                      :agent-id (cli-command-state-agent-id state)
                                      :provider-id (cli-command-state-provider-id state)
                                      :model (cli-command-state-model state))))
                        (%command-result
                         (format nil "Workflow ~A run ~A status=~A steps=~D~@[ condition=~A~]"
                                 (getf result :workflow-id) (getf result :run-id)
                                 (getf result :status)
                                 (length (getf result :steps))
                                 (getf result :condition-text)))))))
               ((string-equal (first words) "resume")
                (let* ((id (second words))
                       (run-id (third words)))
                  (if (or (null id) (null run-id))
                      (%command-result "Usage: /workflow resume ID RUN-ID")
                      (let* ((result (application-service-resume-workflow
                                      service id run-id
                                      :agent-id (cli-command-state-agent-id state)
                                      :provider-id (cli-command-state-provider-id state)
                                      :model (cli-command-state-model state))))
                        (%command-result
                         (format nil "Workflow ~A run ~A status=~A steps=~D~@[ condition=~A~]"
                                 (getf result :workflow-id) (getf result :run-id)
                                 (getf result :status)
                                 (length (getf result :steps))
                                 (getf result :condition-text)))))))
               ((string-equal (first words) "status")
                (let* ((run-id (second words))
                       (result (%command-state-orchestration state))
                       (runs (getf (getf result :state) :workflow-runs))
                       (selected (if run-id
                                     (remove-if-not
                                      (lambda (run) (equal run-id (getf run :run-id)))
                                      runs)
                                     runs)))
                  (%command-result
                   (if (null selected)
                       "(no workflow runs)"
                       (with-output-to-string (stream)
                         (dolist (run selected)
                           (format stream "~A/~A [~A] next-step=~A steps=~D~%"
                                   (getf run :workflow-id) (getf run :run-id)
                                   (getf run :status) (getf run :next-step-index)
                                   (length (getf run :step-results)))))))))
               (t (%command-result
                   "Usage: /workflow [list|run ID [INPUT]|resume ID RUN-ID|status [RUN-ID]]")))
           (error (condition)
             (%command-result (format nil "Workflow command failed: ~A" condition)))))))
  (application-service-human-command-registry service)))
)
