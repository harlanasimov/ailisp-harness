(in-package #:ailh-persistence)

(define-condition persistence-error (harness-error)
  ((reason :initarg :reason
           :reader persistence-error-reason))
  (:report (lambda (condition stream)
             (format stream "Persistence error: ~A" (persistence-error-reason condition))))
  (:documentation "Base condition for persistence protocol errors."))

(define-condition invalid-persistence-config (persistence-error)
  ((reason :initarg :reason
           :reader invalid-persistence-config-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid persistence configuration: ~A"
                     (invalid-persistence-config-reason condition))))
  (:documentation "Signaled when a persistence store or manager is misconfigured."))

(define-condition invalid-persistent-entity (persistence-error)
  ((reason :initarg :reason
           :reader invalid-persistent-entity-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid persistent entity: ~A"
                     (invalid-persistent-entity-reason condition))))
  (:documentation "Signaled when a persistent entity is malformed."))

(define-condition invalid-persistent-event (persistence-error)
  ((reason :initarg :reason
           :reader invalid-persistent-event-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid persistent event: ~A"
                     (invalid-persistent-event-reason condition))))
  (:documentation "Signaled when a persistent event is malformed or not appendable."))

(define-condition concurrency-conflict (persistence-error)
  ((reason :initarg :reason
           :reader persistence-error-reason))
  (:documentation "Base condition for optimistic-concurrency conflicts."))

(define-condition aggregate-version-mismatch (concurrency-conflict)
  ((id :initarg :id :reader aggregate-version-mismatch-id)
   (expected :initarg :expected :initform nil
             :reader aggregate-version-mismatch-expected)
   (actual :initarg :actual :initform nil
           :reader aggregate-version-mismatch-actual)
   (reason :initarg :reason
           :initform "Aggregate version does not match the expected version."
           :reader persistence-error-reason))
  (:report (lambda (condition stream)
             (format stream "Version conflict for ~S (expected ~S, actual ~S): ~A"
                     (aggregate-version-mismatch-id condition)
                     (aggregate-version-mismatch-expected condition)
                     (aggregate-version-mismatch-actual condition)
                     (persistence-error-reason condition))))
  (:documentation "Signaled when optimistic-concurrency expected-version differs from stored version."))

(define-condition event-sequence-conflict (concurrency-conflict)
  ((reason :initarg :reason
           :reader event-sequence-conflict-reason))
  (:report (lambda (condition stream)
             (format stream "Event sequence conflict: ~A"
                     (event-sequence-conflict-reason condition))))
  (:documentation "Signaled when an event chain has a sequence gap or duplicate."))

(define-condition checkpoint-invalid (persistence-error)
  ((reason :initarg :reason
           :reader checkpoint-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid checkpoint: ~A"
                     (checkpoint-invalid-reason condition))))
  (:documentation "Signaled when a checkpoint fails validation or is corrupted."))

(define-condition checkpoint-incompatible (persistence-error)
  ((reason :initarg :reason
           :reader checkpoint-incompatible-reason))
  (:report (lambda (condition stream)
             (format stream "Incompatible checkpoint: ~A"
                     (checkpoint-incompatible-reason condition))))
  (:documentation "Signaled when a checkpoint schema/runtime version cannot be restored."))

(define-condition definition-snapshot-conflict (persistence-error)
  ((definition-id :initarg :definition-id
                  :reader definition-snapshot-conflict-definition-id)
   (definition-version :initarg :definition-version
                       :reader definition-snapshot-conflict-definition-version)
   (reason :initarg :reason
           :initform "Definition snapshot is immutable and already exists with different content."
           :reader persistence-error-reason))
  (:report (lambda (condition stream)
             (format stream "Definition snapshot conflict for ~S version ~S: ~A"
                     (definition-snapshot-conflict-definition-id condition)
                     (definition-snapshot-conflict-definition-version condition)
                     (persistence-error-reason condition))))
  (:documentation "Signaled when attempting to replace an immutable definition snapshot."))

(define-condition idempotency-conflict (persistence-error)
  ((scope :initarg :scope
          :reader idempotency-conflict-scope)
   (key :initarg :key
        :reader idempotency-conflict-key)
   (reason :initarg :reason
           :reader idempotency-conflict-reason))
  (:report (lambda (condition stream)
             (format stream "Idempotency conflict in scope ~S key ~S: ~A"
                     (idempotency-conflict-scope condition)
                     (idempotency-conflict-key condition)
                     (idempotency-conflict-reason condition))))
  (:documentation "Signaled when the same idempotency key is reused with a different request hash."))

(define-condition outbox-error (persistence-error)
  ((reason :initarg :reason
           :reader outbox-error-reason))
  (:report (lambda (condition stream)
             (format stream "Outbox error: ~A" (outbox-error-reason condition))))
  (:documentation "Signaled when an outbox operation is invalid."))

(define-condition inbox-error (persistence-error)
  ((reason :initarg :reason
           :reader inbox-error-reason))
  (:report (lambda (condition stream)
             (format stream "Inbox error: ~A" (inbox-error-reason condition))))
  (:documentation "Signaled when an inbox operation is invalid."))

(define-condition outbox-delivery-uncertain (persistence-error)
  ((reason :initarg :reason
           :reader outbox-delivery-uncertain-reason))
  (:report (lambda (condition stream)
             (format stream "Outbox delivery outcome is uncertain: ~A"
                     (outbox-delivery-uncertain-reason condition))))
  (:documentation "Signaled by an outbox delivery handler when the publish outcome is unknown and requires reconciliation."))

(define-condition runtime-lease-conflict (persistence-error)
  ((runtime-id :initarg :runtime-id
               :reader runtime-lease-conflict-runtime-id)
   (reason :initarg :reason
           :reader runtime-lease-conflict-reason))
  (:report (lambda (condition stream)
             (format stream "Runtime lease conflict for ~S: ~A"
                     (runtime-lease-conflict-runtime-id condition)
                     (runtime-lease-conflict-reason condition))))
  (:documentation "Signaled when an active unexpired runtime lease blocks acquisition."))

(define-condition runtime-lease-lost (persistence-error)
  ((runtime-id :initarg :runtime-id
               :reader runtime-lease-lost-runtime-id)
   (reason :initarg :reason
           :reader runtime-lease-lost-reason))
  (:report (lambda (condition stream)
             (format stream "Runtime lease lost for ~S: ~A"
                     (runtime-lease-lost-runtime-id condition)
                     (runtime-lease-lost-reason condition))))
  (:documentation "Signaled when a runtime attempts to heartbeat/release an expired or superseded lease epoch."))

(define-condition transaction-failed (persistence-error)
  ((reason :initarg :reason
           :reader transaction-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Persistence transaction failed: ~A"
                     (transaction-failed-reason condition))))
  (:documentation "Signaled when a persistence transaction cannot commit."))

(define-condition event-schema-invalid (invalid-persistent-event)
  ((reason :initarg :reason
           :reader event-schema-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid event schema: ~A"
                     (event-schema-invalid-reason condition))))
  (:documentation "Signaled when an event payload cannot be validated, decoded, or upcast."))

(define-condition event-replay-failed (persistence-error)
  ((reason :initarg :reason
           :reader event-replay-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Event replay failed: ~A"
                     (event-replay-failed-reason condition))))
  (:documentation "Signaled when durable event replay cannot reconstruct state."))

(define-condition definition-snapshot-missing (invalid-persistent-entity)
  ((reason :initarg :reason
           :reader definition-snapshot-missing-reason))
  (:report (lambda (condition stream)
             (format stream "Definition snapshot missing: ~A"
                     (definition-snapshot-missing-reason condition))))
  (:documentation "Signaled when a referenced immutable definition snapshot is absent."))

(define-condition artifact-unavailable (persistence-error)
  ((reason :initarg :reason
           :reader artifact-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Artifact unavailable: ~A"
                     (artifact-unavailable-reason condition))))
  (:documentation "Signaled when a persisted artifact reference cannot be resolved."))

(define-condition invalid-persistence-migration (persistence-error)
  ((reason :initarg :reason
           :reader invalid-persistence-migration-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid persistence migration: ~A"
                     (invalid-persistence-migration-reason condition))))
  (:documentation "Signaled when a schema migration registration, checksum, or application is invalid."))

(define-condition persistence-codec-error (persistence-error)
  ((reason :initarg :reason
           :reader persistence-codec-error-reason))
  (:report (lambda (condition stream)
             (format stream "Persistence codec error: ~A"
                     (persistence-codec-error-reason condition))))
  (:documentation "Base condition for persistence codec registration and lookup errors."))

(define-condition invalid-persistence-codec (persistence-codec-error)
  ((reason :initarg :reason
           :reader invalid-persistence-codec-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid persistence codec: ~A"
                     (invalid-persistence-codec-reason condition))))
  (:documentation "Signaled when a persistence codec is malformed or cannot encode/decode a value."))

(define-condition duplicate-persistence-codec (persistence-codec-error)
  ((kind :initarg :kind
         :reader duplicate-persistence-codec-kind)
   (key :initarg :key
        :reader duplicate-persistence-codec-key)
   (version :initarg :version
            :reader duplicate-persistence-codec-version)
   (reason :initarg :reason
           :reader duplicate-persistence-codec-reason))
  (:report (lambda (condition stream)
             (format stream "Duplicate persistence codec ~S/~S version ~D: ~A"
                     (duplicate-persistence-codec-kind condition)
                     (duplicate-persistence-codec-key condition)
                     (duplicate-persistence-codec-version condition)
                     (duplicate-persistence-codec-reason condition))))
  (:documentation "Signaled when a persistence codec is registered without REPLACE."))
