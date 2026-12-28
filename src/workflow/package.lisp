(defpackage #:ailh-workflow
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:+ailisp-harness-version+
                #:compare-versions
                #:plugin
                #:plugin-id
                #:plugin-config-spec
                #:plugin-initialize
                #:plugin-activate
                #:plugin-stop
                #:plugin-unload
                #:plugin-health
                #:make-config-spec
                #:plugin-config-value
                #:plugin-register-resource
                #:plugin-provide-service
                #:diagnostics-emit
                #:context
                #:current-kernel
                #:context-kernel
                #:current-context
                #:current-fiber
                #:fiber-context
                #:kernel-context
                #:kernel-fiber-supervisor
                #:make-context
                #:make-fiber
                #:fiber-start
                #:fiber-join
                #:fiber-cancel
                #:fiber-completed-p)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:import-from #:ailh-security
                #:security-approval-hook
                #:request-security-approval
                #:make-security-request
                #:security-decision-pipeline-for-context
                #:authorize-security-request
                #:security-decision-result-allowed-p
                #:security-decision-result-decision
                #:security-decision-result-approval-required-p
                #:security-decision-result-approval-resolved-p
                #:security-decision-result-approval-approved-p
                #:security-decision-result-approval-reason
                #:security-decision-result-correlation-id
                #:policy-decision-reason)
  (:import-from #:ailh-llm
                #:make-user-message
                #:message-content)
  (:import-from #:ailh-agent-runtime
                #:agent
                #:run-agent
                #:agent-run-result
                #:agent-run-result-final-message
                #:agent-run-result-stop-reason
                #:agent-conversation
                #:conversation-append-message
                #:session-log
                #:session-log-append
                #:session-log-events
                #:extension-event
                #:make-extension-event
                #:extension-event-kind
                #:extension-event-data
                #:agent-cancelled
                #:tool-execution-cancelled)
  (:import-from #:ailh-session
                #:session-handle
                #:session-handle-log
                #:session-handle-append-event
                #:session-handle-flush)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-event-codec
                #:register-persistence-snapshot-codec)
  (:import-from #:ailh-platform
                #:platform-sleep
                #:platform-monotonic-seconds
                #:platform-threading-supported-p
                #:call-with-platform-timeout
                #:platform-timeout
                #:make-lock
                #:with-lock
                #:cancellation-token
                #:cancellation-token-cancelled-p
                #:cancellation-token-reason)
  (:import-from #:ailh-orchestration
                #:orchestration-error
                #:orchestration-budget
                #:charge-budget
                #:check-budget
                #:orchestration-budget-exceeded)
  (:import-from #:ailh-task
                #:task-terminal-state-p)
  (:import-from #:ailh-skills
                #:skill-registry
                #:skill-registry-missing
                #:resolve-skill
                #:render-skill-prompt)
  (:documentation "Durable sequential and versioned DAG workflows, approvals, timers, signals, retries, compensation, and projections.")
  (:export
   #:duplicate-workflow #:duplicate-workflow-id #:duplicate-workflow-step #:duplicate-workflow-step-id
   #:duplicate-workflow-version #:invalid-workflow #:invalid-workflow-activity #:invalid-workflow-execution
   #:invalid-workflow-step #:invalid-workflow-template #:make-workflow #:make-workflow-activity
   #:make-workflow-registry #:make-workflow-step #:make-workflow-version #:make-workflow-version-registry
   #:project-workflow-run #:project-workflow-runs #:project-workflow-version-run #:project-workflow-version-runs
   #:render-workflow-prompt #:resume-workflow #:resume-workflow-version #:run-workflow
   #:run-workflow-version #:workflow #:workflow-activity #:workflow-activity-cycle
   #:workflow-activity-result-activity-id #:workflow-activity-result-attempts #:workflow-activity-result-output #:workflow-activity-result-status
   #:workflow-approval-denied #:workflow-approval-denied-reason #:workflow-cancelled #:workflow-description
   #:workflow-error #:workflow-find-step #:workflow-id #:workflow-max-turns
   #:workflow-metadata #:workflow-registry #:workflow-registry-find #:workflow-registry-ids
   #:workflow-registry-register #:workflow-registry-remove #:workflow-registry-workflows #:workflow-run-result
   #:workflow-run-result-condition #:workflow-run-result-final-output #:workflow-run-result-run-id #:workflow-run-result-step-results
   #:workflow-run-result-stop-reason #:workflow-run-result-structured-outputs #:workflow-run-result-workflow-id #:workflow-step
   #:workflow-step-count #:workflow-step-description #:workflow-step-id #:workflow-step-max-turns
   #:workflow-step-metadata #:workflow-step-prompt #:workflow-step-result #:workflow-step-result-agent-run-result
   #:workflow-step-result-condition #:workflow-step-result-index #:workflow-step-result-output #:workflow-step-result-prompt
   #:workflow-step-result-status #:workflow-step-result-step-id #:workflow-step-result-structured-output #:workflow-step-skill-id
   #:workflow-steps #:workflow-version #:workflow-version-activity #:workflow-version-approval-decision
   #:workflow-version-content-hash #:workflow-version-data #:workflow-version-decide #:workflow-version-find
   #:workflow-version-from-data #:workflow-version-mismatch #:workflow-version-pin #:workflow-version-register
   #:workflow-version-registry #:workflow-version-registry-ids #:workflow-version-registry-remove #:workflow-version-registry-versions
   #:workflow-version-run-result-activity-results #:workflow-version-run-result-compensation-results #:workflow-version-run-result-definition-hash #:workflow-version-run-result-final-output
   #:workflow-version-run-result-outputs #:workflow-version-run-result-resume-at #:workflow-version-run-result-stop-reason #:workflow-version-run-result-structured-outputs
   #:workflow-version-run-result-version #:workflow-version-run-result-waiting-for #:workflow-version-run-result-waiting-kind #:workflow-version-run-result-workflow-id
   #:workflow-version-signal #:workflow-version-valid-p
   ;; Workflow registry core plugin
   #:+workflow-registry-service-contract-version+
   #:workflow-registry-core-plugin
   #:make-workflow-registry-core-plugin))
