(in-package #:mini-agent)

(define-condition mini-agent-error (harness-error)
  ((reason :initarg :reason
           :reader mini-agent-error-reason))
  (:report (lambda (condition stream)
             (format stream "Mini-agent error: ~A"
                     (mini-agent-error-reason condition))))
  (:documentation "Signaled for invalid mini-agent configurations, runs, or tools."))
