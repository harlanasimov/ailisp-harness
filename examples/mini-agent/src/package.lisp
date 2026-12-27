(defpackage #:mini-agent
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:+ailisp-harness-version+
                #:context
                #:context-resolve-service
                #:diagnostics-emit
                #:harness-error
                #:kernel-context
                #:kernel-plugins
                #:kernel-register-plugin
                #:kernel-running-p
                #:kernel-start
                #:kernel-stop
                #:make-config-spec
                #:make-kernel
                #:plugin
                #:plugin-activate
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-health
                #:plugin-id
                #:plugin-initialize
                #:plugin-provide-service
                #:plugin-state
                #:plugin-stop)
  (:import-from #:ailh-ir
                #:make-tool-call
                #:make-tool-definition
                #:make-tool-parameter
                #:tool-call
                #:tool-call-arguments
                #:tool-call-id
                #:tool-call-name
                #:tool-definition
                #:tool-definition-id)
  (:import-from #:ailh-llm
                #:complete-once-with-context
                #:completion-request-messages
                #:completion-request-model
                #:completion-response-finish-reason
                #:completion-response-message
                #:llm-provider
                #:make-assistant-message
                #:make-completion-request
                #:make-completion-response
                #:make-model-gateway
                #:make-provider-registry
                #:make-system-message
                #:make-tool-message
                #:make-user-message
                #:message-content
                #:message-role
                #:message-tool-calls
                #:provider-complete)
  (:documentation "Minimal custom agent built directly on Kernel, Foundation, and LLM infrastructure.

It does not use the AILisp Harness bootstrap host, profiles, or agent runtime:
the example defines its own agent class and tool-calling loop, a custom
AILH-LLM provider, an AILH-IR tool definition, and a Kernel plugin that
publishes the provider registry, model gateway, and agent service.")
  (:export
   #:+mini-agent-provider-id+
   #:+mini-agent-service-id+
   #:make-echo-tool
   #:make-mini-agent
   #:make-mini-agent-plugin
   #:make-mini-agent-tool
   #:mini-agent
   #:mini-agent-context
   #:mini-agent-error
   #:mini-agent-error-reason
   #:mini-agent-execute-tool
   #:mini-agent-max-turns
   #:mini-agent-model
   #:mini-agent-plugin
   #:mini-agent-plugin-agent
   #:mini-agent-provider-id
   #:mini-agent-result
   #:mini-agent-result-final-message
   #:mini-agent-result-messages
   #:mini-agent-result-stop-reason
   #:mini-agent-result-turns
   #:mini-agent-run
   #:mini-agent-system-prompt
   #:mini-agent-tool
   #:mini-agent-tool-definition
   #:mini-agent-tool-handler
   #:mini-agent-tool-id
   #:mini-agent-tools
   #:mini-provider
   #:run-app))
