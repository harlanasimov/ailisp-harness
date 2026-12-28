(defpackage #:ailh-workspace
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:context
                #:context-kernel
                #:context-metadata
                #:current-kernel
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
                #:make-lock
                #:with-lock)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-event-codec
                #:register-persistence-snapshot-codec)
  (:documentation "RFC-0010 Workspace domain entity: identity, ownership/tenant
metadata, lifecycle, resource references, access-policy metadata, retention and
archive rules, and replaceable workspace stores. Filesystem, process, task,
artifact, and Run implementations are consumed outside this module.")
  (:export
   ;; Conditions
   #:workspace-domain-error
   #:workspace-domain-error-reason
   #:workspace-error
   #:invalid-workspace
   #:invalid-workspace-reason
   #:unknown-workspace
   #:unknown-workspace-workspace-id
   #:duplicate-workspace
   #:duplicate-workspace-workspace-id
   #:workspace-version-conflict
   #:workspace-version-conflict-workspace-id
   #:workspace-version-conflict-expected-version
   #:workspace-version-conflict-actual-version
   #:invalid-workspace-transition
   #:invalid-workspace-transition-workspace-id
   #:invalid-workspace-transition-from
   #:invalid-workspace-transition-to
   #:invalid-workspace-transition-reason
   #:workspace-access-denied
   #:workspace-access-denied-workspace-id
   #:workspace-access-denied-action
   #:workspace-access-denied-reason
   #:workspace-retention-conflict
   #:workspace-retention-conflict-workspace-id
   #:workspace-retention-conflict-policy
   #:workspace-resource-error
   #:workspace-resource-error-workspace-id
   #:workspace-resource-error-reason
   ;; Lifecycle
   #:+workspace-states+
   #:+workspace-terminal-states+
   #:+workspace-transition-table+
   #:workspace-state-p
   #:workspace-terminal-state-p
   #:valid-workspace-transition-p
   #:workspace-transition-reason
   ;; Model
   #:workspace
   #:make-workspace
   #:workspace-id
   #:workspace-state
   #:workspace-owner
   #:workspace-tenant-id
   #:workspace-resource-refs
   #:workspace-root-reference
   #:workspace-retention
   #:workspace-access-policy
   #:workspace-created-at
   #:workspace-updated-at
   #:workspace-archived-at
   #:workspace-version
   #:workspace-metadata
   #:workspace-to-plist
   #:workspace-from-plist
   #:workspace-describe
   #:workspace-task-ids
   #:workspace-artifact-ids
   #:workspace-session-ids
   ;; Store protocol
   #:workspace-store
   #:memory-workspace-store
   #:make-workspace-store
   #:make-memory-workspace-store
   #:workspace-store-get
   #:workspace-store-put
   #:workspace-store-delete
   #:workspace-store-list
   #:workspace-store-exists-p
   ;; Service
   #:+workspace-service-contract-version+
   #:workspace-service
   #:make-workspace-service
   #:workspace-service-store
   #:workspace-service-report
   #:create-workspace
   #:get-workspace
   #:find-workspace
   #:list-workspaces
   #:update-workspace
   #:activate-workspace
   #:suspend-workspace
   #:resume-workspace
   #:archive-workspace
   #:delete-workspace
   #:add-workspace-resource
   #:remove-workspace-resource
   #:workspace-associate-task
   #:workspace-associate-artifact
   #:workspace-associate-session
   ;; Core plugin
   #:workspace-core-plugin
   #:make-workspace-core-plugin
   ;; Persistence codecs
   #:register-workspace-persistence-codecs))
