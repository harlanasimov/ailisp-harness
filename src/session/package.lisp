(defpackage #:lisp-harness.session
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<context>
                #:context-get
                #:context-set)
  (:import-from #:lisp-harness.tools
                #:<tool-call>
                #:make-tool-call
                #:tool-call-id
                #:tool-call-name
                #:tool-call-arguments
                #:<tool-definition>
                #:make-tool-definition
                #:tool-definition-id
                #:tool-definition-description
                #:tool-definition-parameters
                #:<tool-parameter>
                #:make-tool-parameter
                #:tool-parameter-name
                #:tool-parameter-type
                #:tool-parameter-description
                #:tool-parameter-required-p
                #:tool-parameter-default
                #:tool-parameter-default-supplied-p)
  (:import-from #:lisp-harness.llm
                #:<message>
                #:make-message
                #:message-role
                #:message-content
                #:message-tool-calls
                #:message-tool-call-id
                #:message-tool-name
                #:<token-usage>
                #:make-token-usage
                #:token-usage-prompt-tokens
                #:token-usage-completion-tokens
                #:token-usage-total-tokens
                #:<completion-request>
                #:make-completion-request
                #:completion-request-model
                #:completion-request-messages
                #:completion-request-temperature
                #:completion-request-max-tokens
                #:completion-request-tools
                #:<completion-response>
                #:make-completion-response
                #:completion-response-message
                #:completion-response-finish-reason
                #:completion-response-model
                #:completion-response-usage)
  (:import-from #:lisp-harness.agent
                #:<conversation>
                #:make-conversation
                #:conversation-messages
                #:<agent>
                #:agent-conversation
                #:agent-trace
                #:<agent-step>
                #:agent-step-index
                #:agent-step-turn
                #:agent-step-kind
                #:agent-step-status
                #:agent-step-condition
                #:<model-step>
                #:make-model-step
                #:model-step-request
                #:model-step-response
                #:<tool-step>
                #:make-tool-step
                #:tool-step-tool-call
                #:tool-step-arguments
                #:tool-step-result
                #:<agent-trace>
                #:make-agent-trace
                #:agent-trace-add-step
                #:agent-trace-steps)
  (:documentation "Session snapshots, serialization, pluggable stores, and replay.

Sessions are immutable snapshots of an agent's conversation messages and
structured trace steps. Stores persist sessions behind generic operations,
with in-memory and S-expression file implementations.")
  (:export
   ;; Session model
   #:<session>
   #:make-session
   #:session-id
   #:session-metadata
   #:session-messages
   #:session-steps
   #:session-message-count
   #:session-step-count
   #:session-from-agent
   ;; Inspection and replay
   #:session-summary
   #:describe-session
   #:restore-session-conversation
   #:restore-session-trace
   #:<session-replay>
   #:replay-session
   #:session-replay-session-id
   #:session-replay-metadata
   #:session-replay-conversation
   #:session-replay-trace
   ;; Stores and context resolution
   #:<session-store>
   #:session-store-save
   #:session-store-load
   #:session-store-delete
   #:session-store-ids
   #:session-store-contains-p
   #:+session-store-context-key+
   #:context-session-store
   #:install-session-store
   #:<memory-session-store>
   #:make-memory-session-store
   #:<file-session-store>
   #:make-file-session-store
   #:file-session-store-directory
   #:save-session-with-context
   #:load-session-with-context
   #:persist-agent-session
   #:persist-agent-session-with-context
   ;; Conditions
   #:session-error
   #:invalid-session-id
   #:invalid-session-id-reason
   #:invalid-session
   #:invalid-session-reason
   #:invalid-session-data
   #:invalid-session-data-reason
   #:invalid-session-store
   #:invalid-session-store-reason
   #:session-store-missing
   #:unknown-session
   #:unknown-session-id
   #:session-persistence-error
   #:session-persistence-error-reason
   #:session-replayed-condition
   #:session-replayed-condition-type-name
   #:session-replayed-condition-message
   #:make-session-replayed-condition))
