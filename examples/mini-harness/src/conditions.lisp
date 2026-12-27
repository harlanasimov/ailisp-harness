(in-package #:mini-harness)

(define-condition mini-harness-error (harness-error)
  ((reason :initarg :reason
           :reader mini-harness-error-reason))
  (:report (lambda (condition stream)
             (format stream "Mini-harness error: ~A"
                     (mini-harness-error-reason condition))))
  (:documentation "Signaled for invalid mini-harness configuration or runs."))
