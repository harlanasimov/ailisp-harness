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
                #:security-manager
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

  (:import-from #:ailh-kernel
                #:context-metadata
                #:kernel-emit-event
                #:current-plugin-id
                #:context-cancellation-token
                #:effect
                #:make-effect
                #:effect-type
                #:effect-payload
                #:effect-context
                #:effect-scope
                #:effect-metadata
                #:effect-deadline
                #:effect-cancellation-token
                #:effect-handler
                #:effect-handler-execute
                #:effect-pipeline
                #:effect-pipeline-register-handler
                #:effect-pipeline-unregister-handler
                #:effect-pipeline-handler
                #:submit-effect
                #:effect-result
                #:effect-result-status
                #:effect-result-value
                #:effect-result-condition
                #:effect-result-succeeded-p
                #:current-effect-cancellation-token
                #:effect-handler-conflict
                #:unknown-effect-handler)
  (:import-from #:ailh-task
                #:task-service
                #:task-store
                #:create-task
                #:find-task
                #:task-ready
                #:task-start
                #:task-complete
                #:task-fail
                #:task-cancel
                #:task-block
                #:task-state)
  (:import-from #:ailh-security
                #:security-pipeline-service)
  (:import-from #:ailh-orchestration
                #:budget-id
                #:budget-used
                #:budget-limit
                #:budget-deadline
                #:budget-remaining
                #:budget-exceeded-p)
  (:import-from #:ailh-event-catalog
                #:current-event-catalog
                #:register-event-type)
  (:import-from #:ailh-json
                #:json-decode
                #:json-value-to-lisp
                #:json-object-p
                #:json-array-p
                #:json-key-to-keyword
                #:json-key-to-string)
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
   #:workflow-version-id #:workflow-version-version #:workflow-version-description
   #:workflow-version-activities #:workflow-version-metadata #:workflow-version-max-turns
   #:workflow-version-parallel-p #:workflow-version-max-parallel #:workflow-version-timeout
   #:workflow-version-deadline #:workflow-version-budget #:workflow-version-activity-count
   #:workflow-activity-id #:workflow-activity-description #:workflow-activity-kind
   #:workflow-activity-prompt #:workflow-activity-max-attempts #:workflow-activity-retry-delay
   #:workflow-activity-timeout #:workflow-activity-skill-id #:workflow-activity-max-turns
   #:workflow-activity-due-at #:workflow-activity-signal-id #:workflow-activity-approval-id
   #:workflow-activity-run-after-skip-p
   #:workflow-activity-output
   #:workflow-activity-handler #:workflow-activity-depends-on #:workflow-activity-condition
   #:workflow-activity-retry-if #:workflow-activity-compensation #:workflow-activity-output-parser
   #:workflow-activity-metadata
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
   #:make-workflow-registry-core-plugin
   #:workflow-definition-invalid #:workflow-plan-invalid #:workflow-plan-invalid-plan-id #:workflow-plan-invalid-reason
#:workflow-dependency-cycle #:workflow-state-conflict #:workflow-state-conflict-workflow-id #:workflow-state-conflict-expected-version
#:workflow-state-conflict-actual-version #:workflow-state-conflict-from #:workflow-state-conflict-to #:workflow-state-conflict-reason
#:workflow-step-failed #:workflow-step-failed-workflow-id #:workflow-step-failed-step-id #:workflow-step-failed-reason
#:workflow-deadline-exceeded #:workflow-deadline-exceeded-workflow-id #:workflow-deadline-exceeded-deadline #:workflow-deadline-exceeded-now
#:workflow-deadline-exceeded-reason #:workflow-budget-exceeded #:workflow-budget-exceeded-workflow-id #:workflow-budget-exceeded-reason
#:workflow-activity-indeterminate #:workflow-activity-indeterminate-workflow-id #:workflow-activity-indeterminate-activity-id
#:workflow-activity-indeterminate-idempotency-key #:workflow-activity-indeterminate-reason #:workflow-lease-lost #:workflow-lease-lost-workflow-id
#:workflow-lease-lost-step-id #:workflow-lease-lost-owner #:workflow-lease-lost-reason #:workflow-recovery-failed #:workflow-recovery-failed-workflow-id
#:workflow-recovery-failed-reason #:workflow-compensation-failed #:workflow-compensation-failed-workflow-id #:workflow-compensation-failed-activity-id
#:workflow-compensation-failed-reason #:workflow-approval-expired #:workflow-approval-expired-workflow-id #:workflow-approval-expired-approval-id
#:workflow-approval-expired-expires-at #:workflow-approval-expired-reason #:workflow-signal-invalid #:workflow-signal-invalid-workflow-id
#:workflow-signal-invalid-signal-id #:workflow-signal-invalid-reason #:workflow-security-denied #:workflow-security-denied-workflow-id
#:workflow-security-denied-step-id #:workflow-security-denied-reason
#:+workflow-states+ #:+workflow-terminal-states+ #:+workflow-step-states+ #:+workflow-step-terminal-states+ #:+workflow-state-transition-table+
#:+workflow-step-state-transition-table+ #:workflow-state-p #:workflow-terminal-state-p #:workflow-step-state-p #:workflow-step-terminal-state-p
#:valid-workflow-state-transition-p #:valid-workflow-step-state-transition-p #:workflow-instance #:make-workflow-instance #:workflow-instance-id
#:workflow-definition-id-of #:workflow-version-of #:workflow-definition-hash #:workflow-status #:workflow-input #:workflow-output
#:workflow-current-state #:workflow-deadline #:workflow-started-at #:workflow-completed-at #:workflow-correlation-id #:workflow-state-version
#:workflow-created-at #:workflow-waiting-kind #:workflow-waiting-for #:workflow-resume-at #:workflow-condition-text #:workflow-initiating-principal
#:workflow-execution-principal #:workflow-delegation-chain #:workflow-tenant-id #:workflow-instance-result #:workflow-instance-definition
#:workflow-step-instances #:workflow-step-instance #:step-instance-id #:step-instance-workflow-id #:step-instance-definition-step-id
#:step-instance-status #:step-instance-attempt #:step-instance-input #:step-instance-output #:step-instance-error #:step-instance-started-at
#:step-instance-completed-at #:step-instance-execution-reference #:step-instance-state-version #:step-instance-idempotency-key
#:step-instance-waiting-kind #:step-instance-waiting-for #:step-instance-resume-at #:step-instance-metadata #:workflow-step-instance-id
#:workflow-step-instance-data #:workflow-step-instance-from-data #:workflow-instance-data #:workflow-instance-from-data #:workflow-transition-state
#:workflow-transition-step-state
#:+workflow-backoff-kinds+ #:retry-policy #:make-retry-policy #:retry-max-attempts #:retry-initial-delay #:retry-max-delay #:retry-backoff
#:retry-jitter #:retry-errors #:retry-deadline #:retry-policy-metadata #:retry-policy-data #:retry-policy-from-data #:retryable-error-p
#:retry-delay-for-attempt #:workflow-budget #:make-workflow-budget #:budget-max-model-tokens #:budget-max-model-cost #:budget-max-tool-calls
#:budget-max-duration #:budget-max-concurrency #:charge-workflow-budget #:check-workflow-budget #:workflow-budget-exceeded-p
#:budget-current-usage #:workflow-budget-data #:workflow-budget-from-spec
#:+workflow-output-parser-types+ #:workflow-output-parser-spec-p #:normalize-workflow-output-parser #:workflow-output-parser-spec
#:parse-workflow-output
#:+workflow-step-kinds+ #:workflow-step-definition #:make-workflow-step-definition #:step-definition-id #:step-definition-name
#:step-definition-kind #:step-definition-dependencies #:step-definition-input-mapping #:step-definition-output-schema
#:step-definition-retry-policy #:step-definition-timeout-policy #:step-definition-compensation #:step-definition-metadata
#:step-definition-skill-id #:step-definition-max-turns #:step-definition-max-attempts #:step-definition-retry-delay #:step-definition-timeout
#:step-definition-due-at #:step-definition-signal-id #:step-definition-approval-id #:step-definition-approval-expires-at #:step-definition-run-after-skip-p
#:step-definition-output #:step-definition-max-iterations #:step-definition-subworkflow-id #:step-definition-tool-id #:step-definition-agent
#:step-definition-idempotency #:step-definition-handler #:step-definition-condition #:step-definition-retry-if #:step-definition-output-parser
#:step-definition-until #:workflow-step-definition-data #:workflow-definition #:make-workflow-definition #:workflow-definition-id
#:workflow-definition-name #:workflow-definition-version #:workflow-definition-description #:workflow-definition-input-schema
#:workflow-definition-output-schema #:workflow-definition-steps #:workflow-definition-dependencies #:workflow-definition-policies
#:workflow-definition-metadata #:workflow-definition-max-turns #:workflow-definition-parallel-p #:workflow-definition-max-parallel
#:workflow-definition-budget #:workflow-definition-timeout #:workflow-definition-deadline #:workflow-definition-data
#:compile-workflow-definition
#:workflow-activity-until #:workflow-activity-approval-expires-at #:workflow-activity-retry-policy #:workflow-activity-max-iterations
#:workflow-activity-subworkflow-id #:workflow-activity-tool-id #:workflow-activity-agent #:workflow-activity-idempotency-key
#:workflow-idempotency-key #:workflow-instance-key-string
#:+plan-statuses+ #:+plan-risk-levels+ #:execution-plan #:make-execution-plan #:plan-id #:plan-goal #:plan-steps #:plan-dependencies
#:plan-assumptions #:plan-constraints #:plan-risk-assessment #:plan-estimated-cost #:plan-estimated-duration #:plan-status #:plan-version
#:plan-metadata #:plan-data #:execution-plan-from-data #:interpret-goal #:extract-constraints #:generate-candidate-plans #:validate-plan
#:assess-plan-risk #:optimize-plan #:approve-plan #:compile-plan #:workflow-compile #:deterministic-planner #:make-deterministic-planner
#:planner-id #:planner-templates #:planner-steps #:plan-validator #:make-plan-validator #:validator-id #:plan-optimizer #:make-plan-optimizer
#:optimizer-id #:plan-approval-manager #:make-plan-approval-manager #:plan-approval-manager-id #:plan-compiler #:make-plan-compiler
#:plan-compiler-id #:plan-revision #:make-plan-revision #:plan-revision-id #:plan-revision-workflow-id #:plan-revision-base
#:plan-revision-plan #:plan-revision-summary #:plan-revision-validation #:plan-revision-status #:validate-plan-revision
#:activate-plan-revision #:plan-revision-data
#:+approval-statuses+ #:+approval-decisions+ #:+human-task-statuses+ #:approval-status-p #:approval-decision-p
#:valid-approval-transition-p #:compute-approval-action-hash #:approval-request #:make-approval-request #:approval-id #:approval-workflow-id
#:approval-step-id #:approval-requested-by #:approval-approver-policy #:approval-action-summary #:approval-action-hash #:approval-status
#:approval-expires-at #:approval-decision #:approval-decided-by #:approval-decided-at #:approval-action-parameters #:approval-target-resource
#:approval-capability-scope #:approval-definition-version #:approval-principal-id #:approval-decision-reason #:approval-metadata
#:approval-request-data #:approval-request-from-data #:approval-request-expired-p #:approval-request-binding-matches-p #:approval-manager
#:make-approval-manager #:approval-manager-id #:approval-manager-event-log #:approval-manager-find #:approval-manager-requests
#:create-approval-request #:validate-approval #:approve-request #:reject-request #:expire-approval #:human-task #:make-human-task
#:human-task-id #:human-task-workflow-id #:human-task-step-id #:human-task-assignment #:human-task-due-date #:human-task-priority
#:human-task-status #:human-task-input-schema #:human-task-output-schema #:human-task-escalation-policy #:human-task-created-at
#:human-task-updated-at #:human-task-result #:human-task-metadata #:transition-human-task
#:+timer-statuses+ #:+signal-statuses+ #:workflow-timer #:make-workflow-timer #:timer-id #:timer-workflow-id #:timer-step-id #:timer-due-at
#:timer-status #:timer-idempotency-key #:timer-created-at #:timer-fired-at #:workflow-signal #:make-workflow-signal #:signal-id
#:signal-workflow-id #:signal-name #:signal-payload #:signal-source #:signal-received-at #:signal-idempotency-key #:signal-status
#:workflow-timer-service #:make-workflow-timer-service #:timer-service-event-log #:schedule-workflow-timer #:workflow-timer-find
#:workflow-timers #:fire-due-workflow-timers #:cancel-workflow-timer #:workflow-signal-service #:make-workflow-signal-service
#:signal-service-event-log #:deliver-workflow-signal #:process-workflow-signal #:workflow-signal-find #:workflow-signals
#:+workflow-activity-statuses+ #:+workflow-reconciliation-results+ #:workflow-activity-record #:make-workflow-activity-record
#:workflow-activity-invalid #:workflow-activity-invalid-reason #:activity-id #:activity-workflow-id #:activity-step-id #:activity-attempt
#:activity-type #:activity-idempotency-key #:activity-status #:activity-input-reference #:activity-result-reference #:activity-external-reference
#:activity-started-at #:activity-completed-at #:activity-metadata #:inspect-activity-status #:reconcile-activity #:retry-activity
#:terminate-activity #:activity-record-data #:workflow-checkpoint #:make-workflow-checkpoint #:checkpoint-id #:checkpoint-workflow-id
#:checkpoint-sequence #:checkpoint-state-reference #:checkpoint-definition-hash #:checkpoint-event-position #:checkpoint-created-at
#:checkpoint-metadata #:workflow-checkpoint-data #:workflow-checkpoint-from-data #:workflow-step-lease #:make-workflow-step-lease
#:workflow-step-lease-workflow-id #:workflow-step-lease-step-id #:workflow-step-lease-owner #:workflow-step-lease-expires-at
#:workflow-step-lease-epoch #:workflow-step-lease-fencing-token #:workflow-step-lease-heartbeat-at #:workflow-step-lease-valid-p
#:workflow-step-lease-store #:make-workflow-step-lease-store #:acquire-workflow-step-lease #:renew-workflow-step-lease
#:release-workflow-step-lease #:validate-workflow-step-lease
#:+workflow-event-types+ #:register-workflow-event-contracts #:project-workflow-instances #:project-workflow-instance #:project-workflow
#:+workflow-activity-dispatch-effect-type+ #:make-workflow-activity-dispatch-effect #:workflow-activity-dispatch-effect-handler
#:workflow-activity-dispatch-service #:install-workflow-activity-effect-handler #:uninstall-workflow-activity-effect-handler
#:submit-workflow-activity-effect
#:+workflow-service-contract-version+ #:workflow-service #:make-workflow-service #:workflow-service-id #:workflow-service-version-registry
#:workflow-service-legacy-registry #:workflow-service-activity-handlers #:workflow-service-step-leases #:workflow-service-approval-manager
#:workflow-service-timer-service #:workflow-service-signal-service #:workflow-service-event-log #:workflow-service-event-sink
#:workflow-service-task-service #:workflow-service-security-manager #:workflow-service-security-pipeline #:workflow-service-approval-hook
#:workflow-service-agent-factory #:workflow-service-skill-registry #:workflow-service-effect-pipeline
#:workflow-service-activity-effect-handler #:workflow-service-planner #:workflow-service-validator #:workflow-service-optimizer
#:workflow-service-compiler #:workflow-service-reconciler #:workflow-register-definition #:workflow-find-definition #:workflow-service-instance
#:workflow-service-instances #:workflow-service-report #:workflow-service-health #:workflow-service-append-event #:workflow-execute-activity
#:workflow-service-execute-effect-activity #:workflow-create-instance #:workflow-start #:workflow-pause #:workflow-resume #:workflow-cancel
#:workflow-schedule-ready-steps #:workflow-dispatch-step #:workflow-compensate #:workflow-classify-recovery #:workflow-reconcile
#:workflow-recover #:create-workflow-checkpoint #:workflow-service-checkpoint #:workflow-service-checkpoints #:restore-workflow-checkpoint
#:revise-workflow-plan #:classify-workflow-recovery #:reconcile-workflow #:recover-workflow #:workflow-require-manual-intervention
#:workflow-service-activity-handler #:register-workflow-activity-handler #:workflow-service-activity-record
#:workflow-service-activity-records
#:define-workflow #:define-plan #:define-activity #:define-approval-policy #:define-compensation
))
