(defpackage #:ailh-event-registry
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error)
  (:documentation "Shared event envelope, versioned descriptors, upcasters/codecs, and consumer handler registry.")
  (:export
   ;; Conditions
   #:event-registry-error
   #:event-registry-error-reason
   #:invalid-event-registry-entry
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
   #:event-handler
   #:event-handler-kind
   #:event-handler-type
   #:event-handler-name
   #:event-handler-function
   #:event-handler-priority
   #:event-handler-metadata
   ;; Registry
   #:event-registry
   #:make-event-registry
   #:current-event-registry
   #:with-event-registry
   #:register-event-type
   #:register-event-upcaster
   #:find-event-descriptor
   #:event-registry-types
   #:event-registry-descriptor-count
   #:register-event-handler
   #:event-registry-handlers
   #:find-event-handler
   #:event-registry-handler-count
   #:event-registry-handlers-for-kind
   ;; Codec and handler dispatch
   #:upcast-event-payload
   #:encode-event-payload
   #:decode-event-payload
   #:encode-event-envelope
   #:decode-event-envelope
   #:dispatch-event-handlers
   #:call-event-handler
   #:event-registry-dump))
