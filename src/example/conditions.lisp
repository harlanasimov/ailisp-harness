(in-package #:ailh-example)

(define-condition example-error (harness-error)
  ((reason :initarg :reason
           :reader example-error-reason))
  (:report (lambda (condition stream)
             (format stream "Example module error: ~A"
                     (example-error-reason condition))))
  (:documentation "Base condition for example module failures."))

(define-condition invalid-example-item (example-error)
  ()
  (:documentation "Signaled when an example item fails validation."))
