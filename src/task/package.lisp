(defpackage #:ailh-task
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:context
                #:context-kernel
                #:context-metadata
                #:current-kernel
                #:kernel-event-bus
                #:kernel-emit-event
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
                #:plugin-provide-service
                #:diagnostics-emit)
  (:import-from #:ailh-platform
                #:platform-universal-time
                #:platform-monotonic-seconds
                #:make-lock
                #:with-lock)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-event-codec
                #:register-persistence-snapshot-codec)
  (:documentation "RFC-0010 Task domain entity, deterministic lifecycle, dependency DAG,
completion criteria, result/run/artifact references, authorization checks, and
replaceable task stores. This package is independent of scheduling, workflow,
agent, and Run implementations.")
  (:export
   ;; Conditions
   #:task-domain-error
   #:task-domain-error-reason
   #:task-error
   #:invalid-task
   #:invalid-task-reason
   #:unknown-task
   #:unknown-task-task-id
   #:duplicate-task
   #:duplicate-task-task-id
   #:task-version-conflict
   #:task-version-conflict-task-id
   #:task-version-conflict-expected-version
   #:task-version-conflict-actual-version
   #:invalid-task-transition
   #:invalid-task-transition-task-id
   #:invalid-task-transition-from
   #:invalid-task-transition-to
   #:invalid-task-transition-reason
   #:task-dependency-cycle
   #:task-dependency-cycle-task-id
   #:task-dependency-cycle-task-ids
   #:task-dependency-error
   #:task-dependency-error-task-id
   #:task-dependency-error-dependency-id
   #:task-dependency-error-reason
   #:task-completion-criteria-failed
   #:task-completion-criteria-failed-task-id
   #:task-completion-criteria-failed-criteria
   #:task-retry-not-allowed
   #:task-retry-not-allowed-task-id
   #:task-access-denied
   #:task-access-denied-action
   #:task-access-denied-task-id
   #:task-access-denied-reason
   ;; Lifecycle and predicates
   #:+task-states+
   #:+task-terminal-states+
   #:+task-retryable-states+
   #:+task-transition-table+
   #:task-state-p
   #:task-terminal-state-p
   #:task-retryable-state-p
   #:valid-task-transition-p
   #:task-dependency-cycle-p
   #:task-transition-reason
   ;; Entity model
   #:task
   #:task-record
   #:make-task
   #:make-task-record
   #:task-id
   #:task-state
   #:task-status
   #:task-objective
   #:task-description
   #:task-owner
   #:task-assignee
   #:task-requirements
   #:task-depends-on
   #:task-completion-criteria
   #:task-run-ids
   #:task-result-ref
   #:task-artifact-refs
   #:task-retry-policy
   #:task-workspace-id
   #:task-session-id
   #:task-created-at
   #:task-updated-at
   #:task-version
   #:task-metadata
   #:task-failure-reason
   #:task-to-plist
   #:task-from-plist
   #:task-completion-criterion-satisfied-p
   #:task-completion-criteria-satisfied-p
   #:task-describe
   ;; Store protocol and memory store
   #:task-store
   #:memory-task-store
   #:make-task-store
   #:make-memory-task-store
   #:task-store-get
   #:task-store-put
   #:task-store-delete
   #:task-store-list
   #:task-store-exists-p
   ;; Service
   #:+task-service-contract-version+
   #:task-service
   #:make-task-service
   #:task-service-store
   #:task-service-report
   #:create-task
   #:get-task
   #:find-task
   #:list-tasks
   #:update-task
   #:add-task-dependency
   #:remove-task-dependency
   #:task-ready
   #:task-start
   #:task-attach-run
   #:task-attach-artifact
   #:task-complete
   #:complete-task
   #:task-fail
   #:task-cancel
   #:cancel-task
   #:task-block
   #:task-reopen
   #:list-ready-tasks
   #:delete-task
   ;; Core plugin
   #:task-core-plugin
   #:make-task-core-plugin
   ;; Persistence codecs
   #:register-task-persistence-codecs))
