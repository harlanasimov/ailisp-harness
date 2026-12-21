(defpackage #:lisp-harness.llm
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<context>
                #:context-get
                #:context-set
                #:diagnostics-emit)
  (:import-from #:lisp-harness.tools
                #:<tool-call>
                #:<tool-definition>
                #:make-tool-call)
  (:documentation "LLM provider abstraction: message/request/response model,
streaming protocol, provider registry, retry/timeout handling, and fake provider.")
  (:export
   ;; Messages and model
   #:<message>
   #:make-message
   #:make-system-message
   #:make-developer-message
   #:make-user-message
   #:make-assistant-message
   #:make-tool-message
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
   #:completion-response-usage
   ;; Streaming
   #:<stream-event>
   #:<text-delta>
   #:make-text-delta
   #:text-delta-text
   #:<stream-finish>
   #:make-stream-finish
   #:stream-finish-finish-reason
   #:stream-finish-usage
   #:<llm-stream>
   #:llm-stream-next
   #:llm-stream-close
   #:collect-llm-stream
   ;; Provider protocol and registry
   #:<llm-provider>
   #:provider-id
   #:provider-complete
   #:provider-stream
   #:+provider-registry-context-key+
   #:<provider-registry>
   #:make-provider-registry
   #:provider-registry-register
   #:provider-registry-find
   #:provider-registry-remove
   #:provider-registry-providers
   #:provider-registry-ids
   #:context-provider-registry
   #:install-provider-registry
   #:resolve-provider
   ;; Retry, timeout, and client helpers
   #:<retry-policy>
   #:make-retry-policy
   #:retry-policy-max-attempts
   #:retry-policy-base-delay
   #:retry-policy-max-delay
   #:retry-policy-multiplier
   #:retry-policy-delay
   #:call-with-retry
   #:complete-with-context
   #:complete-once-with-context
   #:stream-with-context
   #:stream-once-with-context
   ;; Error mapping
   #:retryable-error-p
   #:map-provider-status
   #:make-provider-error
   ;; Fake provider
   #:<fake-provider>
   #:make-fake-provider
   #:fake-provider-calls
   #:fake-provider-clear-calls
   ;; Conditions
   #:llm-error
   #:invalid-llm-message
   #:invalid-llm-message-reason
   #:invalid-completion-request
   #:invalid-completion-request-reason
   #:invalid-completion-response
   #:invalid-completion-response-reason
   #:invalid-stream-event
   #:invalid-stream-event-reason
   #:invalid-retry-policy
   #:invalid-retry-policy-reason
   #:provider-registry-missing
   #:unknown-provider
   #:unknown-provider-id
   #:duplicate-provider
   #:duplicate-provider-id
   #:provider-error
   #:provider-error-provider-id
   #:provider-error-message
   #:provider-error-cause
   #:provider-error-status-code
   #:provider-timeout-error
   #:provider-rate-limit-error
   #:provider-rate-limit-error-retry-after
   #:provider-transient-error
   #:provider-authentication-error
   #:provider-invalid-request-error
   #:provider-response-error
   #:provider-unexpected-error))
