(defpackage #:ailh-orchestration-runtime
  (:use #:cl)
  (:import-from #:ailh-orchestration-runtime-protocol
                #:+orchestration-runtime-context-key+
                #:+orchestration-runtime-service-contract-version+
                #:context-orchestration-runtime
                #:install-orchestration-runtime
                #:load-workflow-file
                #:load-workflow-registry
                #:make-orchestration-runtime
                #:orchestration-cancel-subagent
                #:orchestration-inject-skill-catalog
                #:orchestration-interrupt-subagent
                #:orchestration-register-job
                #:orchestration-register-tools
                #:orchestration-register-workflow
                #:orchestration-reload-skill-catalog
                #:orchestration-run-due-jobs
                #:orchestration-runtime-p
                #:orchestration-runtime-report
                #:orchestration-runtime-skill-catalog
                #:orchestration-runtime-subagent-list
                #:orchestration-runtime-subagent-manager
                #:orchestration-runtime-tool-executor
                #:orchestration-runtime-tool-registry
                #:orchestration-runtime-workflow-agent-factory
                #:orchestration-runtime-workflow-registry
                #:orchestration-session-job-manager
                #:orchestration-session-state-for
                #:orchestration-skill-text
                #:orchestration-tool-definitions
                #:orchestration-tool-id-p
                #:orchestration-tool-ids
                #:orchestration-workflow-result-summary
                #:project-jobs
                #:project-orchestration-state
                #:project-subagents
                #:resume-orchestration-workflow
                #:run-orchestration-workflow)
  (:import-from #:ailh-kernel
                #:+ailisp-harness-version+
                #:context
                #:context-get
                #:context-resolve-service
                #:context-set
                #:context-remove
                #:context-has-p
                #:plugin
                #:plugin-id
                #:plugin-config-spec
                #:plugin-initialize
                #:plugin-start
                #:plugin-stop
                #:plugin-dispose
                #:plugin-health
                #:make-config-spec
                #:plugin-config-value
                #:plugin-register-effect
                #:plugin-provide-service
                #:diagnostics-emit
                #:current-kernel
                #:kernel-service-registry
                #:service-registry-resolve)
  (:import-from #:ailh-tools
                #:make-tool-executor
                #:make-tool-permission
                #:tool-execution-context-agent
                #:tool-execution-context-cancellation-token
                #:tool-execution-context-context
                #:tool-executor
                #:tool-executor-find
                #:tool-executor-find-permission
                #:tool-executor-register
                #:tool-executor-register-permission
                #:tool-executor-remove-permission
                #:tool-executor-unregister
                #:tool-registry
                #:tool-registry-find
                #:tool-registry-register
                #:tool-registry-remove)
  (:import-from #:ailh-platform
                #:deadline-expired-p
                #:make-platform-deadline
                #:platform-sleep)
  (:import-from #:ailh-agent
                #:agent-event-log
                #:agent-model
                #:agent-provider-id
                #:extension-event
                #:extension-event-data
                #:extension-event-kind
                #:instruction-event
                #:instruction-event-metadata
                #:instruction-event-source
                #:make-extension-event
                #:session-event-sequence
                #:session-log
                #:session-log-append
                #:session-log-events)
  (:import-from #:ailh-session
                #:session-handle
                #:session-handle-append-event
                #:session-handle-flush
                #:session-handle-log)
  (:import-from #:ailh-orchestration
                #:+subagent-manager-context-key+
                #:cancel-session-goal
                #:complete-session-goal
                #:continue-session-goal
                #:duplicate-job
                #:enter-plan-mode
                #:exit-plan-mode
                #:invalid-subagent-execution
                #:invalid-task
                #:job-condition
                #:job-id
                #:job-kind
                #:job-manager
                #:job-manager-find
                #:job-manager-jobs
                #:job-manager-register
                #:job-manager-run-due-jobs
                #:job-manager-run-job
                #:job-manager-schedule
                #:job-output-ring
                #:job-result
                #:job-status
                #:make-job-manager
                #:make-subagent
                #:make-task-store
                #:managed-subagent-agent
                #:managed-subagent-depth
                #:managed-subagent-forked-from
                #:managed-subagent-forked-p
                #:managed-subagent-name
                #:managed-subagent-parent-name
                #:managed-subagent-provider-id
                #:managed-subagent-result
                #:managed-subagent-scope
                #:managed-subagent-session-id
                #:managed-subagent-status
                #:managed-subagent-task
                #:orchestration-error
                #:plan-mode-state
                #:project-agent-groups
                #:project-blackboards
                #:project-coordination-runs
                #:project-handoffs
                #:project-supervisors
                #:project-todos
                #:session-goal
                #:set-session-goal
                #:subagent-cancel
                #:subagent-interrupt
                #:subagent-manager
                #:subagent-manager-active-count
                #:subagent-manager-find
                #:subagent-manager-fork
                #:subagent-manager-list
                #:subagent-manager-max-active-subagents
                #:subagent-manager-max-depth
                #:subagent-manager-providers
                #:subagent-manager-spawn
                #:subagent-provider-ids
                #:subagent-run-result-budget-exceeded-p
                #:subagent-run-result-condition
                #:subagent-run-result-output
                #:subagent-run-result-status
                #:subagent-run-result-tool-call-count
                #:subagent-run-result-turns
                #:subagent-send-message
                #:task-assigned-agent-id
                #:task-blocked-by
                #:task-id
                #:task-owner
                #:task-projection
                #:task-result-of
                #:task-result-status
                #:task-revision
                #:task-status
                #:task-store
                #:task-store-create
                #:task-store-query
                #:task-store-update
                #:task-title
                #:task-write-scopes
                #:unknown-job
                #:unknown-managed-subagent
                #:write-todos)
  (:import-from #:ailh-skills
                #:+skill-catalog-context-key+
                #:context-skill-catalog
                #:context-skill-registry
                #:inject-skill-catalog
                #:invalid-skill-selection
                #:skill-catalog
                #:skill-catalog-ids
                #:skill-catalog-layers
                #:skill-catalog-registry
                #:skill-catalog-reload
                #:skill-catalog-revision
                #:skill-catalog-skills
                #:skill-id
                #:skill-instructions
                #:skill-layer-directory
                #:skill-layer-name
                #:skill-layer-priority
                #:skill-loader-tool-definition
                #:skill-metadata
                #:skill-name
                #:skill-registry
                #:skill-registry-find
                #:skill-registry-ids
                #:skill-registry-missing
                #:skill-registry-skills
                #:unknown-skill)
  (:import-from #:ailh-workflow
                #:+workflow-registry-context-key+
                #:invalid-workflow
                #:invalid-workflow-execution
                #:make-workflow
                #:make-workflow-registry
                #:make-workflow-step
                #:project-workflow-run
                #:project-workflow-runs
                #:project-workflow-version-runs
                #:resume-workflow
                #:run-workflow
                #:workflow
                #:workflow-description
                #:workflow-id
                #:workflow-max-turns
                #:workflow-registry
                #:workflow-registry-find
                #:workflow-registry-ids
                #:workflow-registry-register
                #:workflow-registry-remove
                #:workflow-registry-workflows
                #:workflow-run-result-condition
                #:workflow-run-result-final-output
                #:workflow-run-result-run-id
                #:workflow-run-result-step-results
                #:workflow-run-result-stop-reason
                #:workflow-run-result-structured-outputs
                #:workflow-run-result-workflow-id
                #:workflow-step-count
                #:workflow-step-max-turns
                #:workflow-step-result-condition
                #:workflow-step-result-output
                #:workflow-step-result-status
                #:workflow-step-result-step-id
                #:workflow-step-result-structured-output)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:make-tool-parameter)
  (:documentation "Core orchestration runtime package implementing the :orchestration-runtime service contract, product tools, and :core/orchestration plugin.")
  (:export
   #:+orchestration-runtime-context-key+ #:context-orchestration-runtime
   #:install-orchestration-runtime #:load-workflow-file #:load-workflow-registry
   #:make-orchestration-runtime #:orchestration-cancel-subagent
   #:orchestration-inject-skill-catalog #:orchestration-interrupt-subagent
   #:orchestration-register-job #:orchestration-register-tools
   #:orchestration-register-workflow #:orchestration-reload-skill-catalog
   #:orchestration-run-due-jobs #:orchestration-runtime
   #:orchestration-runtime-report #:orchestration-runtime-skill-catalog
   #:orchestration-runtime-subagent-list
   #:orchestration-runtime-subagent-manager
   #:orchestration-runtime-tool-executor #:orchestration-runtime-tool-registry
   #:orchestration-runtime-workflow-agent-factory
   #:orchestration-runtime-workflow-registry #:orchestration-session-job-manager
   #:orchestration-session-state-for #:orchestration-skill-text
   #:orchestration-tool-definitions #:orchestration-tool-id-p
   #:orchestration-tool-ids #:orchestration-workflow-result-summary
   #:project-jobs #:project-orchestration-state #:project-subagents
   #:resume-orchestration-workflow #:run-orchestration-workflow
   ;; Orchestration runtime core plugin
   #:+orchestration-runtime-service-contract-version+
   #:orchestration-runtime-core-plugin
   #:make-orchestration-runtime-core-plugin))
