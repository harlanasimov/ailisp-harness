(in-package #:ailh-agent-codec)

(define-condition event-codec-error (harness-error)
  ((reason :initarg :reason
           :reader event-codec-error-reason))
  (:report (lambda (condition stream)
             (format stream "Event codec error: ~A"
                     (event-codec-error-reason condition))))
  (:documentation "Signaled when an event or shared payload datum cannot be encoded or decoded."))

(defun %invalid-codec-data (control &rest arguments)
  (error 'event-codec-error
         :reason (apply #'format nil control arguments)))
