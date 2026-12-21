(defpackage #:lisp-harness.control
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<kernel>
                #:<plugin-info>
                #:kernel-snapshot
                #:kernel-snapshot-state
                #:kernel-snapshot-plugins
                #:kernel-snapshot-start-order
                #:kernel-snapshot-context-keys
                #:plugin-info-id
                #:plugin-info-name
                #:plugin-info-version
                #:plugin-info-status
                #:plugin-info-dependencies
                #:plugin-info-optional-dependencies
                #:plugin-info-version-requirements
                #:plugin-info-config
                #:plugin-info-class-name)
  (:import-from #:lisp-harness.tools
                #:<tool-call>
                #:tool-call-id
                #:tool-call-name
                #:tool-call-arguments
                #:<tool-definition>
                #:tool-definition-id)
  (:import-from #:lisp-harness.llm
                #:<message>
                #:message-role
                #:message-content
                #:message-tool-calls
                #:message-tool-call-id
                #:message-tool-name
                #:<token-usage>
                #:token-usage-prompt-tokens
                #:token-usage-completion-tokens
                #:token-usage-total-tokens
                #:<completion-request>
                #:completion-request-model
                #:completion-request-messages
                #:completion-request-temperature
                #:completion-request-max-tokens
                #:completion-request-tools
                #:<completion-response>
                #:completion-response-message
                #:completion-response-finish-reason
                #:completion-response-model
                #:completion-response-usage)
  (:import-from #:lisp-harness.agent
                #:<agent>
                #:agent-provider-id
                #:agent-model
                #:agent-running-p
                #:agent-conversation
                #:agent-trace
                #:conversation-messages
                #:agent-trace-steps
                #:agent-step-index
                #:agent-step-turn
                #:agent-step-kind
                #:agent-step-status
                #:agent-step-condition
                #:<model-step>
                #:model-step-request
                #:model-step-response
                #:<tool-step>
                #:tool-step-tool-call
                #:tool-step-arguments
                #:tool-step-result)
  (:import-from #:lisp-harness.session
                #:<session>
                #:<session-store>
                #:session-store-load
                #:session-store-ids
                #:unknown-session
                #:session-summary
                #:session-messages
                #:session-steps
                #:session-id
                #:session-metadata
                #:session-message-count
                #:session-step-count)
  (:documentation "SLY/SLIME-friendly control plane and read-only inspection for Emacs.")
  (:export
   ;; Control plane
   #:<control-plane>
   #:make-control-plane
   #:*control-plane*
   #:default-control-plane
   #:install-control-plane
   ;; Registries
   #:control-kernel-register
   #:control-kernel-find
   #:control-kernel-remove
   #:control-kernel-ids
   #:control-agent-register
   #:control-agent-find
   #:control-agent-remove
   #:control-agent-ids
   #:control-store-register
   #:control-store-find
   #:control-store-remove
   #:control-store-ids
   ;; Kernel and plugin inspection
   #:kernel-data
   #:plugins-data
   #:render-kernel
   #:render-plugins
   ;; Session inspection
   #:sessions-data
   #:session-data
   #:render-sessions
   #:render-session
   ;; Agent trace inspection
   #:agents-data
   #:agent-trace-data
   #:render-agents
   #:render-agent-trace
   ;; Conditions
   #:control-plane-error
   #:invalid-control-id
   #:invalid-control-id-reason
   #:duplicate-control-entry
   #:duplicate-control-entry-kind
   #:duplicate-control-entry-id
   #:unknown-control-entry
   #:unknown-control-entry-kind
   #:unknown-control-entry-id
   #:control-plane-missing))
