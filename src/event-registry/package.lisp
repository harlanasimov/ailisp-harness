(defpackage #:lisp-harness.event-registry
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error)
  (:documentation "Declarative session-event descriptors, versioning/upcasting, and consumer handler registry.")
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
   ;; Descriptors and handlers
   #:<event-descriptor>
   #:event-descriptor-type
   #:event-descriptor-version
   #:event-descriptor-class-name
   #:event-descriptor-encoder
   #:event-descriptor-decoder
   #:event-descriptor-upcasters
   #:event-descriptor-metadata
   #:<event-handler>
   #:event-handler-kind
   #:event-handler-type
   #:event-handler-name
   #:event-handler-function
   #:event-handler-priority
   #:event-handler-metadata
   ;; Registry
   #:<event-registry>
   #:make-event-registry
   #:*event-registry*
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
   #:encode-event-payload
   #:decode-event-payload
   #:dispatch-event-handlers
   #:call-event-handler
   #:event-registry-dump))
