(in-package #:lisp-harness.runtime)

(define-condition runtime-error (harness-error)
  ((reason :initarg :reason :reader runtime-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (runtime-error-reason condition))))
  (:documentation "Base condition for default runtime assembly failures."))

(define-condition invalid-runtime-config (runtime-error)
  ()
  (:documentation "Signaled when a profile runtime configuration is invalid."))
