(in-package #:ailh-application)

(define-condition application-error (error)
  ((reason :initarg :reason
           :reader application-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (application-error-reason condition))))
  (:documentation "Internal adapter failure translated to a public service condition."))
