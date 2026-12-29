(defpackage #:ailh-ir
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:documentation "Provider-independent model/tool intermediate representation.

This layer owns tool calls, tool parameter schemas, tool definitions, and their
base validation conditions so the model gateway and concrete providers do not
depend on the tool execution system.")
  (:export
   ;; Conditions
   #:tool-error
   #:invalid-tool-call
   #:invalid-tool-call-reason
   #:invalid-tool-parameter
   #:invalid-tool-parameter-reason
   #:invalid-tool-definition
   #:invalid-tool-definition-reason
   #:tool-definition-invalid
   #:tool-definition-invalid-reason
   ;; Tool calls
   #:tool-call
   #:make-tool-call
   #:tool-call-id
   #:tool-call-name
   #:tool-call-arguments
   ;; Parameters and definitions
   #:tool-parameter
   #:make-tool-parameter
   #:tool-parameter-name
   #:tool-parameter-type
   #:tool-parameter-description
   #:tool-parameter-required-p
   #:tool-parameter-default
   #:tool-parameter-default-supplied-p
   #:tool-definition
   #:make-tool-definition
   #:tool-definition-id
   #:tool-definition-description
   #:tool-definition-parameters
   #:tool-definition-output-type
   #:tool-definition-output-validator
   #:tool-definition-content-projector
   #:tool-definition-timeout
   #:tool-definition-host-mode
   #:tool-definition-concurrency-safety
   #:tool-definition-side-effect-p
   #:tool-definition-version
   #:tool-definition-name
   #:tool-definition-input-schema
   #:tool-definition-output-schema
   #:tool-definition-provider-id
   #:tool-definition-operation
   #:tool-definition-side-effect-class
   #:tool-definition-idempotency
   #:tool-definition-required-capabilities
   #:tool-definition-security-profile
   #:tool-definition-error-contract
   #:tool-definition-tags
   #:tool-definition-metadata))
