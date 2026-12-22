(defpackage #:ailh-agent-protocol
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error)
  (:documentation "Provider-, session-, and control-independent protocol for the agent runtime.")
  (:export
   ;; Conditions
   #:agent-runtime-error
   #:agent-runtime-error-reason
   #:invalid-agent-runtime-transition
   #:invalid-agent-runtime-transition-from
   #:invalid-agent-runtime-transition-to
   #:invalid-agent-runtime-transition-reason
   ;; Run state and transitions
   #:agent-run-state
   #:agent-run-state-agent
   #:agent-run-state-max-turns
   #:agent-run-state-hooks
   #:agent-run-state-cancellation-token
   #:agent-run-state-turn-limit
   #:agent-run-state-phase
   #:agent-run-state-current-turn
   #:agent-run-state-current-step
   #:agent-run-state-current-kind
   #:agent-run-state-turns
   #:agent-run-state-last-response
   #:agent-run-state-last-assistant-message
   #:agent-run-state-stop-reason
   #:agent-run-state-condition
   #:agent-run-state-telemetry-context
   #:agent-runtime-run-phases
   #:agent-runtime-terminal-phase-p
   #:agent-runtime-active-phase-p
   #:agent-runtime-transition-allowed-p
   #:agent-runtime-valid-transition-p
   #:agent-runtime-transition-state
   ;; Context hooks
   #:context-controller
   #:agent-context-prepare-request
   #:agent-context-recover-request
   #:agent-context-observe-response
   #:agent-context-report
   #:agent-compact-context
   #:agent-context-project-tool-output
   ;; Event query
   #:agent-runtime-event-type
   #:agent-runtime-event-sequence
   #:agent-runtime-query-events
   #:agent-runtime-filter-events
   #:agent-runtime-latest-event
   ;; Tool dispatch
   #:agent-runtime-tool-definition
   #:agent-runtime-tool-definitions
   #:agent-runtime-dispatch-tool
   ;; Lifecycle observations and run entry
   #:agent-runtime-observe-lifecycle
   #:agent-runtime-run))
