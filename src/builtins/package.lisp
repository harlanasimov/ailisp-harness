(defpackage #:lisp-harness.builtins
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<context>)
  (:import-from #:lisp-harness.tools
                #:tool-error
                #:tool-definition-id
                #:make-tool-definition
                #:make-tool-parameter
                #:make-tool-permission
                #:tool-permission-tool-id
                #:tool-registry-register
                #:tool-executor-register
                #:tool-executor-register-permission
                #:authorize-tool-path
                #:write-tool-file
                #:run-tool-process
                #:tool-process-result-exit-code
                #:tool-process-result-stdout
                #:tool-process-result-stderr
                #:tool-process-result-stdout-truncated-p
                #:tool-process-result-stderr-truncated-p
                #:tool-execution-context-definition
                #:tool-execution-context-permission
                #:tool-execution-context-sandbox-policy
                #:tool-execution-context-cancellation-token
                #:tool-execution-context-question-hook
                #:tool-execution-context-timeout
                #:tool-cancellation-requested-p
                #:sandbox-policy-mode
                #:sandbox-policy-allow-network-p
                #:sandbox-denied
                #:tool-permission-denied
                #:tool-execution-cancelled
                #:tool-timeout-error
                #:tool-question-error
                #:<question-request>
                #:make-question-request
                #:request-user-question)
  (:import-from #:lisp-harness.context
                #:<content-store>
                #:make-memory-content-store
                #:content-store-get
                #:artifact-not-found)
  (:import-from #:lisp-harness.attachments
                #:<attachment-store>
                #:make-attachment-store
                #:attachment-store-ingest-file
                #:attachment-id
                #:attachment-locator
                #:attachment-kind
                #:attachment-media-type
                #:attachment-name
                #:attachment-size
                #:attachment-digest
                #:attachment-error)
  (:import-from #:lisp-harness.providers
                #:json-decode
                #:json-encode
                #:make-json-object
                #:json-object-p
                #:json-object-get
                #:json-array-p
                #:json-array-items
                #:json-error)
  (:documentation "Built-in filesystem, shell, web, interaction, and artifact tools over the guarded pipeline.")
  (:export
   ;; Conditions
   #:builtin-tool-error
   #:builtin-tool-error-reason
   ;; Configuration
   #:<web-config>
   #:make-web-config
   #:web-config-enabled-p
   #:web-config-allowed-domains
   #:web-config-denied-domains
   #:web-config-max-redirects
   #:web-config-max-bytes
   #:web-config-timeout
   #:web-config-search-backend
   #:web-config-search-endpoint
   #:web-config-search-api-key-env
   #:web-config-allow-private-network-p
   #:web-config-effective-plist
   ;; Web transport seam
   #:<web-request>
   #:make-web-request
   #:web-request-method
   #:web-request-url
   #:web-request-headers
   #:web-request-body
   #:web-request-timeout
   #:web-request-max-bytes
   #:web-request-cancellation-token
   #:<web-response>
   #:make-web-response
   #:web-response-status
   #:web-response-headers
   #:web-response-body
   #:web-response-url
   #:web-response-truncated-p
   #:web-response-header
   #:<web-transport>
   #:web-transport-fetch
   #:<function-web-transport>
   #:make-function-web-transport
   #:<curl-web-transport>
   #:make-curl-web-transport
   #:curl-web-transport-executable
   ;; Catalog and registration
   #:builtin-tool-definitions
   #:builtin-tool-ids
   #:register-builtin-tools))
