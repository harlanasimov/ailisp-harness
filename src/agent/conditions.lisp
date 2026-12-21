(in-package #:lisp-harness.agent)

(define-condition agent-error (harness-error)
  ()
  (:documentation "Base condition for agent runtime errors."))

(define-condition invalid-agent-configuration (agent-error)
  ((reason :initarg :reason
           :reader invalid-agent-configuration-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent configuration: ~A"
                     (invalid-agent-configuration-reason condition))))
  (:documentation "Signaled when an agent is constructed with invalid settings."))

(define-condition agent-already-running (agent-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Agent is already running.")))
  (:documentation "Signaled when RUN-AGENT is called on an agent that is already executing."))
