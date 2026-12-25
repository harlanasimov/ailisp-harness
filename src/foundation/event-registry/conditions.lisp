(in-package #:ailh-event-registry)

(define-condition event-registry-error (harness-error)
  ((reason :initarg :reason
           :initform "Event registry error."
           :reader event-registry-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (event-registry-error-reason condition))))
  (:documentation "Base condition for event descriptor and handler registry failures."))

(define-condition invalid-event-registry-entry (event-registry-error)
  ((type :initarg :type :initform nil :reader invalid-event-registry-entry-type))
  (:report (lambda (condition stream)
             (format stream "Invalid event registry entry~@[ ~S~]: ~A"
                     (invalid-event-registry-entry-type condition)
                     (event-registry-error-reason condition))))
  (:documentation "Signaled for malformed, duplicate, or unknown registry entries."))

(define-condition unknown-event-type (event-registry-error)
  ((type :initarg :type :reader unknown-event-type-name))
  (:report (lambda (condition stream)
             (format stream "Unknown event type ~S." (unknown-event-type-name condition))))
  (:documentation "Signaled when no descriptor is registered for an event type."))

(define-condition invalid-event-version (event-registry-error)
  ((type :initarg :type :reader invalid-event-version-type)
   (value :initarg :value :reader invalid-event-version-value)
   (current :initarg :current :reader invalid-event-version-current))
  (:report (lambda (condition stream)
             (format stream "Unsupported event version ~S for type ~S (current version ~S)."
                     (invalid-event-version-value condition)
                     (invalid-event-version-type condition)
                     (invalid-event-version-current condition))))
  (:documentation "Signaled for invalid, future, or missing-upcaster event versions."))

(define-condition duplicate-event-type (invalid-event-registry-entry)
  ((existing-version :initarg :existing-version
                     :initform nil
                     :reader duplicate-event-type-existing-version))
  (:report (lambda (condition stream)
             (format stream "Event type ~S is already registered~@[ at version ~S~]."
                     (invalid-event-registry-entry-type condition)
                     (duplicate-event-type-existing-version condition))))
  (:documentation "Signaled when an event type is registered without :REPLACE."))

(define-condition duplicate-event-upcaster (invalid-event-registry-entry)
  ((from-version :initarg :from-version
                 :reader duplicate-event-upcaster-from-version))
  (:report (lambda (condition stream)
             (format stream "An upcaster from version ~D already exists for event type ~S."
                     (duplicate-event-upcaster-from-version condition)
                     (invalid-event-registry-entry-type condition))))
  (:documentation "Signaled when an upcaster for the same from-version is registered twice."))

(define-condition event-version-conflict (invalid-event-registry-entry)
  ((version :initarg :version
            :reader event-version-conflict-version)
   (current-version :initarg :current-version
                    :reader event-version-conflict-current-version))
  (:report (lambda (condition stream)
             (format stream "Event type ~S version ~S conflicts with current version ~S."
                     (invalid-event-registry-entry-type condition)
                     (event-version-conflict-version condition)
                     (event-version-conflict-current-version condition))))
  (:documentation "Signaled for a descriptor downgrade or an out-of-range upcaster version."))

(define-condition invalid-event-envelope (invalid-event-registry-entry)
  ()
  (:report (lambda (condition stream)
             (format stream "Invalid event envelope~@[ ~S~]: ~A"
                     (invalid-event-registry-entry-type condition)
                     (event-registry-error-reason condition))))
  (:documentation "Signaled when an EVENT-ENVELOPE field is malformed."))

(define-condition invalid-event-payload (event-registry-error)
  ((type :initarg :type :initform nil :reader invalid-event-payload-type)
   (path :initarg :path :initform "$" :reader invalid-event-payload-path)
   (schema :initarg :schema :initform nil :reader invalid-event-payload-schema))
  (:report (lambda (condition stream)
             (format stream "Invalid event payload~@[ ~S~] at ~A: ~A"
                     (invalid-event-payload-type condition)
                     (invalid-event-payload-path condition)
                     (event-registry-error-reason condition))))
  (:documentation "Signaled when an event payload fails its descriptor schema."))

(define-condition event-contract-violation (event-registry-error)
  ((type :initarg :type :initform nil :reader event-contract-violation-type)
   (expected :initarg :expected :initform nil :reader event-contract-violation-expected)
   (actual :initarg :actual :initform nil :reader event-contract-violation-actual))
  (:report (lambda (condition stream)
             (format stream "Event contract violation for ~S: expected ~S, got ~S: ~A"
                     (event-contract-violation-type condition)
                     (event-contract-violation-expected condition)
                     (event-contract-violation-actual condition)
                     (event-registry-error-reason condition))))
  (:documentation "Signaled when an event dispatch or descriptor invariant is violated."))
