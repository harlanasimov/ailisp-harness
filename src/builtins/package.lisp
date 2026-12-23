(defpackage #:ailh-builtins
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:context)
  (:import-from #:ailh-tools
                #:make-tool-permission
                #:tool-permission-tool-id
                #:tool-registry-register
                #:tool-executor-register
                #:tool-executor-register-permission
                #:authorize-tool-path
                #:authorize-tool-operation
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
                #:question-request
                #:make-question-request
                #:request-user-question)
  (:import-from #:ailh-content
                #:content-store
                #:make-memory-content-store
                #:content-store-get
                #:artifact-not-found
                #:attachment-store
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
  (:import-from #:ailh-config
                #:config-default-value
                #:default-config-schema-registry
                #:normalize-config-plist
                #:config-field-spec
                #:register-default-config-domain)
  (:import-from #:ailh-json
                #:json-decode
                #:json-encode
                #:make-json-object
                #:make-json-array
                #:json-object-p
                #:json-object-get
                #:json-array-p
                #:json-array-items
                #:json-error
                #:json-key-to-string)
  (:import-from #:ailh-transport
                #:http-transport
                #:make-http-request
                #:http-transport-open-stream
                #:http-stream-status
                #:http-stream-headers
                #:http-stream-url
                #:http-stream-next-line
                #:http-stream-close
                #:curl-http-transport
                #:make-curl-http-transport
                #:http-configuration-error
                #:http-transport-error
                #:http-transport-error-kind
                #:http-transport-error-message
                #:http-transport-unavailable
                #:transport-error-reason)
  (:import-from #:ailh-execution-core
                #:advanced-terminal-error
                #:advanced-code-execution-error
                #:advanced-browser-adapter-error
                #:advanced-computer-use-adapter-error
                #:advanced-worktree-error
                #:advanced-terminal-shell
                #:advanced-code-executables
                #:advanced-worktree-git-executable
                #:advanced-workspace-for
                #:advanced-terminal-open
                #:advanced-terminal-send
                #:advanced-terminal-read
                #:advanced-terminal-close
                #:advanced-terminal-list
                #:advanced-run-code
                #:advanced-browser-action
                #:advanced-computer-action
                #:advanced-worktree-create
                #:advanced-worktree-enter
                #:advanced-worktree-exit
                #:advanced-worktree-list
                #:advanced-worktree-active
                #:advanced-worktree-remove)
  (:import-from #:ailh-platform
                #:platform-file-kind
                #:current-platform
                #:platform-process-kill
                #:platform-sleep
                #:platform-now
                #:platform-universal-time
)
  (:import-from #:ailh-telemetry
                #:call-with-telemetry-span
                #:make-telemetry-metric
                #:record-telemetry-metric)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:make-tool-parameter
                #:tool-definition-id
                #:tool-error)
  (:documentation "Built-in filesystem, shell, web, interaction, and artifact tools over the guarded pipeline.")
  (:export
   ;; Conditions
   #:builtin-tool-error
   #:builtin-tool-error-reason
   ;; Configuration
   #:web-config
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
   #:web-request
   #:make-web-request
   #:web-request-method
   #:web-request-url
   #:web-request-headers
   #:web-request-body
   #:web-request-timeout
   #:web-request-max-bytes
   #:web-request-cancellation-token
   #:web-response
   #:make-web-response
   #:web-response-status
   #:web-response-headers
   #:web-response-body
   #:web-response-url
   #:web-response-truncated-p
   #:web-response-header
   #:web-transport
   #:web-transport-fetch
   #:function-web-transport
   #:make-function-web-transport
   #:curl-web-transport
   #:make-curl-web-transport
   #:curl-web-transport-executable
   ;; Catalog and registration
   #:builtin-tool-definitions
   #:builtin-tool-ids
   #:register-builtin-tools))
