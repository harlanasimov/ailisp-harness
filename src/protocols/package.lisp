(defpackage #:ailh-protocols
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:+ailisp-harness-release+)
  (:import-from #:ailh-services
                #:ensure-application-service
                #:application-service-host
                #:application-service-auth-token
                #:application-service-control-protocol-version
                #:application-service-request
                #:application-service-follow
                #:application-service-current-cursor
                #:application-service-default-control-call)
  (:import-from #:ailh-json
                #:json-object
                #:make-json-object
                #:json-object-p
                #:json-object-entries
                #:json-object-get
                #:json-object-has-key-p
                #:json-array
                #:make-json-array
                #:json-array-p
                #:json-array-items
                #:json-decode
                #:json-encode
                #:invalid-json
                #:json-error
                #:json-error-message
                #:json-error-position
                #:json-schema-error
                #:json-schema-error-reason
                #:lisp-value-to-json)
  (:import-from #:ailh-event-registry
                #:current-event-registry
                #:register-event-handler
                #:call-event-handler)
  (:import-from #:ailh-transport
                #:transport-json-key
                #:transport-json-keyword
                #:json-to-transport-data
                #:transport-data-to-json
                #:json-rpc-error
                #:json-rpc-error-code
                #:json-rpc-error-message
                #:json-rpc-error-data
                #:json-rpc-parse-error
                #:json-rpc-invalid-request
                #:json-rpc-method-not-found
                #:json-rpc-invalid-params
                #:json-rpc-internal-error
                #:+json-rpc-version+
                #:+json-rpc-parse-error-code+
                #:+json-rpc-invalid-request-code+
                #:+json-rpc-method-not-found-code+
                #:+json-rpc-invalid-params-code+
                #:+json-rpc-internal-error-code+
                #:+json-rpc-server-error-code+
                #:+json-rpc-not-found-code+
                #:+json-rpc-auth-required-code+
                #:json-rpc-message
                #:json-rpc-message-kind
                #:json-rpc-message-id
                #:json-rpc-message-method
                #:json-rpc-message-params
                #:json-rpc-message-result
                #:json-rpc-message-error
                #:json-rpc-message-raw
                #:parse-json-rpc-message
                #:make-json-rpc-request
                #:make-json-rpc-notification
                #:make-json-rpc-result
                #:make-json-rpc-error
                #:json-rpc-encode-line
                #:json-rpc-write-message
                #:json-rpc-read-message
                #:json-rpc-client
                #:make-json-rpc-client
                #:json-rpc-client-notify
                #:json-rpc-client-request
                #:json-rpc-client-call
                #:json-rpc-client-read-response
                #:json-rpc-client-notifications
                #:json-rpc-client-clear-notifications)
  (:import-from #:ailh-platform
                #:make-lock
                #:with-lock
                #:spawn-thread
                #:join-thread
                #:thread-alive-p
                #:platform-threading-supported-p
                #:platform-sleep
                #:platform-universal-time
)
  (:export
   ;; Conditions
   #:protocol-error
   #:protocol-error-reason
   #:protocol-adapter-error
   #:protocol-adapter-error-reason
   #:protocol-control-error
   #:protocol-control-error-method
   #:protocol-control-error-code
   #:protocol-control-error-message
   #:protocol-control-error-details
   ;; JSON value conversion
   #:protocol-json-key
   #:protocol-json-keyword
   #:json-to-protocol-data
   #:protocol-data-to-json
   #:protocol-json-value
   #:protocol-json-encode
   #:protocol-json-object
   #:protocol-json-array
   #:protocol-json-object-p
   #:protocol-json-array-p
   #:protocol-json-event-envelope
   ;; JSON-RPC 2.0 codec and minimal client
   #:condition-to-json-rpc-error
   ;; Control adapter
   #:control-adapter
   #:make-control-adapter
   #:control-adapter-service
   #:control-adapter-host
   #:control-adapter-token
   #:control-adapter-provider-id
   #:control-adapter-model
   #:control-adapter-system-prompt
   #:control-adapter-max-turns
   #:control-adapter-request
   #:control-adapter-result
   #:control-adapter-capabilities
   #:control-adapter-methods
   #:control-method-keyword
   #:protocol-control-default-call
   ;; SDK JSON-RPC stdio endpoint
   #:sdk-server
   #:make-sdk-server
   #:sdk-serve-stream
   #:sdk-handle-line
   ;; ACP stdio server
   #:acp-server
   #:make-acp-server
   #:acp-serve-stream
   #:acp-handle-line
   #:acp-server-sessions))
