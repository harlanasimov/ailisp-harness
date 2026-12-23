(in-package #:ailh-template-example)

(define-condition template-error (harness-error)
  ((reason :initarg :reason
           :reader template-error-reason))
  (:report (lambda (condition stream)
             (format stream "Template module error: ~A"
                     (template-error-reason condition))))
  (:documentation "Base condition for template module failures."))

(define-condition invalid-template-item (template-error)
  ()
  (:documentation "Signaled when a template item fails validation."))
