(defpackage #:lisp-harness.protocols
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:+lisp-harness-version+
                #:+lisp-harness-release+)
  (:import-from #:lisp-harness.control
                #:<control-host>
                #:control-host-auth-token
                #:control-host-request
                #:control-host-follow
                #:control-host-current-cursor
                #:control-host-capabilities
                #:+control-protocol-version+)
  (:import-from #:lisp-harness.providers
                #:<json-object>
                #:make-json-object
                #:json-object-p
                #:json-object-entries
                #:json-object-get
                #:json-object-has-key-p
                #:<json-array>
                #:make-json-array
                #:json-array-p
                #:json-array-items
                #:json-decode
                #:json-encode
                #:invalid-json
                #:json-error
                #:json-error-message
                #:json-error-position)
  (:export
   ;; Conditions
   #:protocol-error
   #:protocol-error-reason
   #:protocol-adapter-error
   #:protocol-adapter-error-reason
   #:json-rpc-error
   #:json-rpc-error-code
   #:json-rpc-error-message
   #:json-rpc-error-data
   #:json-rpc-parse-error
   #:json-rpc-invalid-request
   #:json-rpc-method-not-found
   #:json-rpc-invalid-params
   #:json-rpc-internal-error
   #:protocol-control-error
   #:protocol-control-error-method
   #:protocol-control-error-code
   #:protocol-control-error-message
   #:protocol-control-error-details
   ;; JSON value conversion
   #:protocol-json-key
   #:protocol-json-keyword
   #:json->protocol-data
   #:protocol-data->json
   ;; JSON-RPC 2.0 codec and minimal client
   #:+json-rpc-version+
   #:+json-rpc-parse-error-code+
   #:+json-rpc-invalid-request-code+
   #:+json-rpc-method-not-found-code+
   #:+json-rpc-invalid-params-code+
   #:+json-rpc-internal-error-code+
   #:+json-rpc-server-error-code+
   #:+json-rpc-not-found-code+
   #:+json-rpc-auth-required-code+
   #:<json-rpc-message>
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
   #:condition->json-rpc-error
   #:json-rpc-encode-line
   #:json-rpc-write-message
   #:json-rpc-read-message
   #:<json-rpc-client>
   #:make-json-rpc-client
   #:json-rpc-client-notify
   #:json-rpc-client-request
   #:json-rpc-client-call
   #:json-rpc-client-read-response
   #:json-rpc-client-notifications
   #:json-rpc-client-clear-notifications
   ;; Control adapter
   #:<control-adapter>
   #:make-control-adapter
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
   ;; SDK JSON-RPC stdio endpoint
   #:<sdk-server>
   #:make-sdk-server
   #:sdk-serve-stream
   #:sdk-handle-line
   ;; ACP stdio server
   #:<acp-server>
   #:make-acp-server
   #:acp-serve-stream
   #:acp-handle-line
   #:acp-server-sessions))
