(in-package #:ailh-cli)

;;; Query/report formatters for model, context, orchestration, and workflows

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
          (format stream "Context: configured=~A (~A) model=~A effective=~A source=~A output-reserve=~A pressure=~A critical=~A~%"
                  (getf context :configured-window)
                  (if (getf context :configured-explicit-p) "explicit" "auto")
                  (or (getf context :model-context-window) "unknown")
                  (getf context :effective-window)
                  (or (getf context :budget-source) "default")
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

(defun cli-format-model-list (result)
  "Format a provider model list RESULT as human-readable text."
  (with-output-to-string (stream)
    (format stream "Provider: ~A~@[ default-model=~A~]~%Source: ~A~%Models (~D):~%"
            (or (getf result :provider-id) "(none)")
            (getf result :default-model)
            (string-downcase (string (or (getf result :source) :catalog)))
            (or (getf result :model-count) 0))
    (let ((models (getf result :models)))
      (if (null models)
          (format stream "  (none)~%")
          (dolist (entry models)
            (let ((id (or (getf entry :id) (getf entry :model))))
              (format stream "  - ~A" id)
              (when (getf entry :context-window)
                (format stream " context-window=~A" (getf entry :context-window)))
              (when (getf entry :max-output-tokens)
                (format stream " max-output-tokens=~A"
                        (getf entry :max-output-tokens)))
              (when (getf entry :owned-by)
                (format stream " owned-by=~A" (getf entry :owned-by)))
              (format stream "~%")))))
    (when (getf result :remote-error)
      (format stream "Remote query error: ~A~%" (getf result :remote-error)))))

(defun %cli-diagnostic-id-string (id)
  (cond
    ((keywordp id) (format nil ":~A" (symbol-name id)))
    ((symbolp id) (symbol-name id))
    (t (or id "unknown"))))

(defun cli-format-diagnostic-issue (issue)
  "Format one runtime/CLI diagnostic ISSUE as a readable line."
  (let ((kind (getf issue :kind))
        (id (%cli-diagnostic-id-string
             (or (getf issue :id) (getf issue :plugin-id))))
        (issue-type (getf issue :issue))
        (message (getf issue :message)))
    (case kind
      (:mcp
       (format nil "MCP server ~A is not ready (~A)~@[: ~A~]"
               id issue-type message))
      (:lsp
       (format nil "LSP server ~A is not ready (~A)~@[: ~A~]"
               id issue-type message))
      (:web-search
       (format nil "Web search backend ~A is not ready (~A)~@[: ~A~]"
               id issue-type message))
      (t
       (format nil "~A ~A issue (~A)~@[: ~A~]"
               (or kind "runtime") id issue-type message)))))

(defun cli-format-diagnostics-summary (data)
  "Format diagnostics DATA (raw diagnostics or report) as readable readiness text."
  (let* ((runtime (or (getf data :runtime-assembly) (getf data :runtime)))
         (control-data (or (getf data :diagnostics) data))
         (readiness (and runtime (getf runtime :readiness)))
         (mcp (and readiness (getf readiness :mcp)))
         (web (and readiness (getf readiness :web)))
         (kernel-health (and (listp control-data)
                             (getf control-data :health)))
         (service-graph (and (listp control-data)
                             (getf control-data :service-graph)))
         (plugin-states (and (listp control-data)
                             (getf control-data :plugin-states)))
         (bootstrap-data
           (or (and (listp data) (getf data :bootstrap-diagnostics))
               (and (listp control-data) (getf control-data :bootstrap-diagnostics))
               (and (listp data) (getf data :bootstrap))))
         (warnings
           (remove-duplicates
            (append (copy-list (getf data :warnings))
                    (copy-list (getf data :deprecations))
                    (copy-list (and (listp control-data)
                                    (getf control-data :warnings)))
                    (copy-list (and bootstrap-data (getf bootstrap-data :warnings))))
            :test #'equal))
         (deprecation-policy
           (or (getf data :deprecation-policy)
               (and bootstrap-data (getf bootstrap-data :deprecation-policy))))
         (issues (append (copy-list (getf data :issues))
                         (copy-list (getf (getf data :diagnostics) :issues))
                         (copy-list (and runtime (getf runtime :issues))))))
    (with-output-to-string (stream)
      (format stream "Diagnostics: ~A~%" (if (null issues) "ok" "degraded"))
      (when readiness
        (format stream "Readiness: ~A~%"
                (if (getf readiness :ok) "ok" "degraded"))
        (if (null mcp)
            (format stream "MCP servers: none~%")
            (progn
              (format stream "MCP servers (~D):~%" (length mcp))
              (dolist (entry mcp)
                (format stream "  ~A [~A] ready=~A usable=~A~@[ reason=~A~]~@[ - ~A~]~%"
                        (%cli-diagnostic-id-string (getf entry :id))
                        (getf entry :status)
                        (if (getf entry :ready-p) "yes" "no")
                        (if (getf entry :usable-p) "yes" "no")
                        (getf entry :reason)
                        (getf entry :message)))))
        (when web
          (let ((fetch (getf web :fetch))
                (search (getf web :search)))
            (format stream "Web fetch: ~A~@[ (~A)~]~@[ - ~A~]~%"
                    (getf fetch :status)
                    (getf fetch :reason)
                    (getf fetch :message))
            (format stream "Web search: ~A~@[ backend=~A~]~@[ reason=~A~]~@[ env=~A~]~@[ credential=~A~]~@[ - ~A~]~%"
                    (getf search :status)
                    (and (getf search :backend)
                         (%cli-diagnostic-id-string (getf search :backend)))
                    (getf search :reason)
                    (getf search :credential-env)
                    (cond
                      ((null (getf search :credential-env)) "not-required")
                      ((getf search :credential-available-p) "available")
                      (t "missing"))
                    (getf search :message)))))
      (when plugin-states
        (format stream "Plugin states (~D):~%" (length plugin-states))
        (dolist (state plugin-states)
          (format stream "  ~A [~A] waiting=~A degraded=~A~%"
                  (%cli-diagnostic-id-string (getf state :id))
                  (getf state :status)
                  (if (getf state :waiting-p) "yes" "no")
                  (if (getf state :degraded-p) "yes" "no"))))
      (when kernel-health
        (format stream "Kernel health: ~A waiting=~D degraded=~D~%"
                (if (getf kernel-health :ok) "ok" "degraded")
                (length (getf kernel-health :waiting-plugins))
                (length (getf kernel-health :degraded-plugins)))
        (dolist (issue (getf kernel-health :issues))
          (format stream "  health issue [~A] ~A~%"
                  (getf issue :issue)
                  (or (getf issue :message)
                      (getf issue :plugin-id)))))
      (when service-graph
        (let ((services (getf service-graph :services))
              (missing-required (getf service-graph :missing-required))
              (missing-optional (getf service-graph :missing-optional)))
          (format stream "Service graph: ~D service(s), ~D edge(s), ~D missing required, ~D missing optional~%"
                  (length services)
                  (length (getf service-graph :edges))
                  (length missing-required)
                  (length missing-optional))
          (dolist (service services)
            (unless (getf service :available-p)
              (format stream "  service ~A unavailable: ~A provider=~A~%"
                      (getf service :id) (getf service :reason)
                      (getf service :provider-id))))))
      (if (null issues)
          (format stream "Issues: none~%")
          (progn
            (format stream "Issues (~D):~%" (length issues))
            (dolist (issue issues)
              (format stream "  - ~A~%"
                      (cli-format-diagnostic-issue issue)))))
      (when warnings
        (format stream "Deprecation warnings (~D):~%" (length warnings))
        (dolist (warning warnings)
          (format stream "  - [~(~A~)] ~A~@[ replacement: ~A~]~@[ migration: ~A~]~@[ removal: ~A~]~%"
                  (getf warning :code)
                  (getf warning :message)
                  (getf warning :replacement)
                  (getf warning :migration)
                  (getf warning :removal-task)))
        (when deprecation-policy
          (format stream "Deprecation policy: ~A (earliest removal: ~A; docs: ~A)~%"
                  (getf deprecation-policy :migration-window)
                  (getf deprecation-policy :earliest-removal)
                  (getf deprecation-policy :documentation)))))))
