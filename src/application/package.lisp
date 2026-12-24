(defpackage #:ailh-application
  (:use #:cl)
  (:import-from #:ailh-llm
                #:make-completion-request
                #:context-provider-registry
                #:provider-registry-find
                #:provider-registry-missing
                #:install-model-routes-from-config
                #:routing-provider
                #:routing-provider-default-model)
  (:import-from #:ailh-llm-providers
                #:install-provider-from-config)
  (:import-from #:ailh-session
                #:session-backend
                #:make-memory-session-backend
                #:make-file-session-backend
                #:open-session-handle
                #:session-handle-close
                #:project-session-handle
                #:unknown-session)
  (:import-from #:ailh-context
                #:make-token-meter-for-model
                #:token-meter-budget
                #:estimate-request-tokens
                #:context-budget-pressure)
  (:import-from #:ailh-content
                #:attachment-error
                #:attachment-id
                #:attachment-kind
                #:attachment-locator
                #:attachment-media-type
                #:attachment-name
                #:attachment-size
                #:attachment-store-ingest-file
                #:attachment-to-image-block
                #:attachment-to-file-block)
  (:import-from #:ailh-observability
                #:make-otlp-exporter
                #:otlp-export-session-handle
                #:otlp-export-session-handle-traces
                #:otlp-export-session-handle-metrics)
  (:import-from #:ailh-orchestration
                #:session-goal
                #:set-session-goal
                #:continue-session-goal
                #:complete-session-goal
                #:cancel-session-goal
                #:plan-mode-state
                #:enter-plan-mode
                #:exit-plan-mode
                #:project-todos
                #:write-todos
                #:make-todo-item
                #:job-manager-find
                #:job-manager-run-job
                #:job-status)
  (:import-from #:ailh-product-adapter
                #:orchestration-session-state-for
                #:orchestration-session-job-manager)
  (:import-from #:ailh-persistence
                #:make-recovery-manager
                #:initialize-recovery-manager
                #:run-recovery-cycle
                #:recovery-status
                #:default-recovery-policy)
  (:export
   #:application-error
   #:application-error-reason
   #:application-make-session-backend
   #:application-session-backend-p
   #:application-unknown-session-p
   #:application-context-session-metrics
   #:application-export-session-otlp
   #:application-install-profile-providers
   #:application-provider-default-model
   #:application-ingest-file-attachment
   #:application-plan-mode-state
   #:application-enter-plan-mode
   #:application-exit-plan-mode
   #:application-make-todo-item
   #:application-project-todos
   #:application-write-todos
   #:application-session-goal
   #:application-set-session-goal
   #:application-complete-session-goal
   #:application-continue-session-goal
   #:application-cancel-session-goal
   #:application-run-orchestration-job
   #:application-run-recovery)
  (:documentation "Application service implementation adapters from host-facing services to concrete capability and provider APIs."))
