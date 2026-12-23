(in-package #:ailh-agent-lifecycle)

(define-condition agent-lifecycle-error (harness-error)
  ()
  (:documentation "Base condition for agent runtime manager errors."))

(define-condition invalid-agent-definition (agent-lifecycle-error)
  ((reason :initarg :reason :reader invalid-agent-definition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent definition: ~A"
                     (invalid-agent-definition-reason condition))))
  (:documentation "Agent definition data or configuration is invalid."))

(define-condition agent-definition-conflict (agent-lifecycle-error)
  ((id :initarg :id :reader agent-definition-conflict-id)
   (version :initarg :version :reader agent-definition-conflict-version))
  (:report (lambda (condition stream)
             (format stream "Agent definition ~S version ~A conflicts with an existing definition."
                     (agent-definition-conflict-id condition)
                     (agent-definition-conflict-version condition))))
  (:documentation "Agent definition registration conflicts with an existing id/version."))

(define-condition unknown-agent-definition (agent-lifecycle-error)
  ((id :initarg :id :reader unknown-agent-definition-id)
   (version :initarg :version :initform nil
            :reader unknown-agent-definition-version))
  (:report (lambda (condition stream)
             (format stream "No agent definition registered for id ~S~@[ version ~A~]."
                     (unknown-agent-definition-id condition)
                     (unknown-agent-definition-version condition))))
  (:documentation "Referenced agent definition is not registered."))

(define-condition invalid-agent-state-transition (agent-lifecycle-error)
  ((agent-id :initarg :agent-id :reader invalid-agent-state-transition-agent-id)
   (from :initarg :from :reader invalid-agent-state-transition-from)
   (to :initarg :to :reader invalid-agent-state-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid agent instance ~S transition ~S -> ~S."
                     (invalid-agent-state-transition-agent-id condition)
                     (invalid-agent-state-transition-from condition)
                     (invalid-agent-state-transition-to condition))))
  (:documentation "Requested agent instance state transition is not allowed."))

(define-condition invalid-agent-run-transition (agent-lifecycle-error)
  ((run-id :initarg :run-id :reader invalid-agent-run-transition-run-id)
   (from :initarg :from :reader invalid-agent-run-transition-from)
   (to :initarg :to :reader invalid-agent-run-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid agent run ~S transition ~S -> ~S."
                     (invalid-agent-run-transition-run-id condition)
                     (invalid-agent-run-transition-from condition)
                     (invalid-agent-run-transition-to condition))))
  (:documentation "Requested agent run status transition is not allowed."))

(define-condition unknown-agent-instance (agent-lifecycle-error)
  ((id :initarg :id :reader unknown-agent-instance-id))
  (:report (lambda (condition stream)
             (format stream "Unknown agent instance ~S."
                     (unknown-agent-instance-id condition))))
  (:documentation "Referenced agent instance is not registered."))

(define-condition unknown-agent-run (agent-lifecycle-error)
  ((id :initarg :id :reader unknown-agent-run-id))
  (:report (lambda (condition stream)
             (format stream "Unknown agent run ~S."
                     (unknown-agent-run-id condition))))
  (:documentation "Referenced agent run is not registered."))

(define-condition invalid-agent-middleware (agent-lifecycle-error)
  ((reason :initarg :reason :reader invalid-agent-middleware-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent middleware: ~A"
                     (invalid-agent-middleware-reason condition))))
  (:documentation "Agent middleware definition or ordering is invalid."))

(define-condition agent-lifecycle-recovery-error (agent-lifecycle-error)
  ((reason :initarg :reason :reader agent-lifecycle-recovery-error-reason))
  (:report (lambda (condition stream)
             (format stream "Agent runtime recovery failed: ~A"
                     (agent-lifecycle-recovery-error-reason condition))))
  (:documentation "Agent lifecycle recovery failed to restore durable state."))
