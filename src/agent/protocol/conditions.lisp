(in-package #:ailh-agent-protocol)

(define-condition agent-runtime-error (harness-error)
  ((reason :initarg :reason
           :initform nil
           :reader agent-runtime-error-reason))
  (:report (lambda (condition stream)
             (format stream "Agent runtime protocol error: ~A"
                     (or (agent-runtime-error-reason condition)
                         "unspecified protocol violation"))))
  (:documentation "Base condition for agent runtime protocol violations."))

(define-condition invalid-agent-runtime-transition (agent-runtime-error)
  ((from :initarg :from
         :initform nil
         :reader invalid-agent-runtime-transition-from)
   (to :initarg :to
       :reader invalid-agent-runtime-transition-to)
   (reason :initarg :reason
           :initform nil
           :reader invalid-agent-runtime-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent runtime transition ~S -> ~S: ~A"
                     (invalid-agent-runtime-transition-from condition)
                     (invalid-agent-runtime-transition-to condition)
                     (or (invalid-agent-runtime-transition-reason condition)
                         "transition is not allowed"))))
  (:documentation "Signaled when a run state transition or phase is invalid."))

(defun %invalid-runtime (control &rest arguments)
  (error 'agent-runtime-error
         :reason (apply #'format nil control arguments)))
