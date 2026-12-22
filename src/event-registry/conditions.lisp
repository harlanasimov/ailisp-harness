(in-package #:lisp-harness.event-registry)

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
