(defpackage #:lisp-harness.agent
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<context>)
  (:import-from #:lisp-harness.tools
                #:<tool-call>
                #:tool-call-id
                #:tool-call-name
                #:tool-call-arguments
                #:<tool-definition>
                #:tool-definition-id
                #:<tool-registry>
                #:make-tool-registry
                #:tool-registry-find
                #:tool-registry-definitions
                #:<tool-executor>
                #:make-tool-executor
                #:execute-tool-call
                #:make-tool-execution-context
                #:unknown-tool)
  (:import-from #:lisp-harness.llm
                #:<message>
                #:make-system-message
                #:make-tool-message
                #:message-role
                #:message-tool-calls
                #:make-completion-request
                #:<completion-response>
                #:completion-response-message
                #:complete-with-context
                #:<retry-policy>
                #:make-retry-policy)
  (:documentation "Agent runtime: conversation state, bounded turn loop, and step trace.")
  (:export
   ;; Conversation
   #:<conversation>
   #:make-conversation
   #:conversation-append-message
   #:conversation-append-messages
   #:conversation-messages
   #:conversation-length
   #:conversation-last-message
   ;; Structured trace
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
   #:agent-trace-steps
   #:agent-trace-length
   #:agent-trace-clear
   ;; Agent and loop
   #:<agent>
   #:make-agent
   #:agent-context
   #:agent-provider-id
   #:agent-model
   #:agent-conversation
   #:agent-tool-registry
   #:agent-tool-executor
   #:agent-trace
   #:agent-max-turns
   #:agent-temperature
   #:agent-max-tokens
   #:agent-retry-policy
   #:agent-timeout
   #:agent-running-p
   #:<agent-run-result>
   #:agent-run-result-final-message
   #:agent-run-result-stop-reason
   #:agent-run-result-turns
   #:agent-run-result-last-response
   #:run-agent
   ;; Conditions
   #:agent-error
   #:invalid-agent-configuration
   #:invalid-agent-configuration-reason
   #:agent-already-running))
