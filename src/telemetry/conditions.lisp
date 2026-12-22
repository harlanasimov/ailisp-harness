(in-package #:lisp-harness.telemetry)

(define-condition telemetry-error (harness-error)
  ((reason :initarg :reason :reader telemetry-error-reason))
  (:report (lambda (condition stream)
             (format stream "Telemetry error: ~A" (telemetry-error-reason condition))))
  (:documentation "Base condition for internal telemetry errors."))

(define-condition invalid-telemetry-record (telemetry-error)
  ()
  (:documentation "Signaled when a telemetry context, span, metric, or collector is invalid."))
