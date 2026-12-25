(defpackage #:ailh-event-catalog
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+event-dispatch-modes+
                #:event-dispatch-mode-p
                #:event-contract
                #:event-contract-type
                #:validate-event-contract-dispatch
                #:register-event-contract
                #:find-event-contract
                #:event-contract-registry-types
                #:default-event-contract-registry)
  (:documentation "Shared event envelope, versioned descriptors, upcasters/codecs, and consumer handler registry.")
  (:export
   ;; Conditions
   #:event-catalog-error
   #:event-catalog-error-reason
   #:invalid-event-catalog-entry
   #:unknown-event-type
   #:unknown-event-type-name
   #:invalid-event-version
   #:invalid-event-version-type
   #:invalid-event-version-value
   #:invalid-event-version-current
   #:duplicate-event-type
   #:duplicate-event-type-existing-version
   #:duplicate-event-upcaster
   #:duplicate-event-upcaster-from-version
   #:event-version-conflict
   #:event-version-conflict-version
   #:event-version-conflict-current-version
   #:invalid-event-envelope
   #:invalid-event-payload
   #:invalid-event-payload-type
   #:invalid-event-payload-path
   #:invalid-event-payload-schema
   #:event-contract-violation
   #:event-contract-violation-type
   #:event-contract-violation-expected
   #:event-contract-violation-actual
   ;; Event envelope
   #:event-envelope
   #:make-event-envelope
   #:event-envelope-id
   #:event-envelope-type
   #:event-envelope-version
   #:event-envelope-payload
   #:event-envelope-metadata
   #:event-envelope-correlation-id
   #:event-envelope-causation-id
   #:event-envelope-occurred-at
   ;; Descriptors and handlers
   #:event-descriptor
   #:event-descriptor-type
   #:event-descriptor-version
   #:event-descriptor-class-name
   #:event-descriptor-encoder
   #:event-descriptor-decoder
   #:event-descriptor-upcasters
   #:event-descriptor-metadata
   #:event-descriptor-dispatch-mode
   #:event-descriptor-payload-schema
   #:event-descriptor-key-event-p
   #:event-handler
   #:event-handler-kind
   #:event-handler-type
   #:event-handler-name
   #:event-handler-function
   #:event-handler-priority
   #:event-handler-metadata
   ;; Event catalog
   #:event-catalog
   #:event-catalog-p
   #:make-event-catalog
   #:event-catalog-contract-registry
   #:current-event-catalog
   #:with-event-catalog
   #:register-event-type
   #:register-event-upcaster
   #:find-event-descriptor
   #:event-catalog-types
   #:event-catalog-descriptor-count
   #:register-event-handler
   #:event-catalog-handlers
   #:find-event-handler
   #:event-catalog-handler-count
   #:event-catalog-handlers-for-kind
   ;; Codec and handler dispatch
   #:upcast-event-payload
   #:encode-event-payload
   #:decode-event-payload
   #:encode-event-envelope
   #:decode-event-envelope
   #:dispatch-event-handlers
   #:call-event-handler
   #:event-catalog-dump
   ;; Payload schemas and contract diagnostics
   #:validate-event-payload-schema-spec
   #:validate-event-payload-schema
   #:event-payload-schema-valid-p
   #:validate-event-payload
   #:check-event-dispatch-mode
   #:event-catalog-contract-report
   #:event-catalog-diagnostics))
