(in-package #:lisp-harness.observability)

(define-condition observability-error (harness-error)
  ((reason :initarg :reason :reader observability-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (observability-error-reason condition))))
  (:documentation "Base condition for observability/export failures."))

(define-condition invalid-otlp-config (observability-error)
  ()
  (:documentation "Signaled for invalid OTLP exporter configuration."))

(define-condition otlp-export-error (observability-error)
  ((status :initarg :status :initform nil :reader otlp-export-error-status)
   (exported-records :initarg :exported-records :initform 0
                     :reader otlp-export-error-exported-records))
  (:report (lambda (condition stream)
             (format stream "OTLP export failed~@[ (HTTP ~S)~]: ~A"
                     (otlp-export-error-status condition)
                     (observability-error-reason condition))))
  (:documentation "Signaled when an OTLP HTTP export request fails."))
