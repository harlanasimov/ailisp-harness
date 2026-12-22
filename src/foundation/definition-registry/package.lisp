(defpackage #:ailh-definition-registry
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:compare-versions)
  (:import-from #:ailh-platform
                #:make-lock
                #:with-lock)
  (:documentation "Shared definition descriptor, adaptation protocol, and versioned registry contract.")
  (:export
   ;; Conditions
   #:definition-error
   #:definition-error-reason
   #:invalid-definition-descriptor
   #:invalid-definition-descriptor-reason
   #:unknown-definition
   #:unknown-definition-kind
   #:unknown-definition-id
   #:unknown-definition-version
   #:duplicate-definition
   #:duplicate-definition-kind
   #:duplicate-definition-id
   #:duplicate-definition-version
   #:duplicate-definition-existing-content-hash
   #:duplicate-definition-content-hash
   #:invalid-definition-transition
   #:invalid-definition-transition-kind
   #:invalid-definition-transition-id
   #:invalid-definition-transition-version
   #:invalid-definition-transition-from
   #:invalid-definition-transition-to
   ;; Status, version, and validation helpers
   #:+definition-default-version+
   #:+definition-initial-status+
   #:+definition-statuses+
   #:+definition-terminal-statuses+
   #:valid-definition-id-p
   #:valid-definition-version-p
   #:definition-status-p
   #:definition-terminal-status-p
   #:definition-transition-allowed-p
   ;; Descriptors
   #:definition-descriptor
   #:make-definition-descriptor
   #:definition-descriptor-p
   #:definition-descriptor-id
   #:definition-descriptor-kind
   #:definition-descriptor-version
   #:definition-descriptor-schema
   #:definition-descriptor-source
   #:definition-descriptor-owner
   #:definition-descriptor-status
   #:definition-descriptor-lifecycle
   #:definition-descriptor-content-hash
   #:definition-descriptor-metadata
   #:definition-descriptor-content
   #:definition-descriptor-canonical-data
   #:definition-descriptor-data
   #:definition-descriptor-from-data
   #:definition-descriptor-valid-p
   #:definition-descriptor-with-status
   #:definition-digest
   ;; Adaptation protocol
   #:definition-descriptor-of
   ;; Registry
   #:definition-registry
   #:make-definition-registry
   #:definition-registry-register
   #:definition-registry-unregister
   #:definition-registry-find
   #:definition-registry-list
   #:definition-registry-ids
   #:definition-registry-versions
   #:definition-registry-count
   #:definition-registry-set-status
   #:definition-registry-dump))
