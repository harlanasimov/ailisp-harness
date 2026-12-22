(in-package #:lisp-harness.agent-runtime)

(define-condition agent-runtime-error (harness-error)
  ()
  (:documentation "Base condition for agent runtime manager errors."))

(define-condition invalid-agent-definition (agent-runtime-error)
  ((reason :initarg :reason :reader invalid-agent-definition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent definition: ~A"
                     (invalid-agent-definition-reason condition)))))

(define-condition agent-definition-conflict (agent-runtime-error)
  ((id :initarg :id :reader agent-definition-conflict-id)
   (version :initarg :version :reader agent-definition-conflict-version))
  (:report (lambda (condition stream)
             (format stream "Agent definition ~S version ~A conflicts with an existing definition."
                     (agent-definition-conflict-id condition)
                     (agent-definition-conflict-version condition)))))

(define-condition unknown-agent-definition (agent-runtime-error)
  ((id :initarg :id :reader unknown-agent-definition-id)
   (version :initarg :version :initform nil
            :reader unknown-agent-definition-version))
  (:report (lambda (condition stream)
             (format stream "No agent definition registered for id ~S~@[ version ~A~]."
                     (unknown-agent-definition-id condition)
                     (unknown-agent-definition-version condition)))))

(define-condition invalid-agent-state-transition (agent-runtime-error)
  ((agent-id :initarg :agent-id :reader invalid-agent-state-transition-agent-id)
   (from :initarg :from :reader invalid-agent-state-transition-from)
   (to :initarg :to :reader invalid-agent-state-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid agent instance ~S transition ~S -> ~S."
                     (invalid-agent-state-transition-agent-id condition)
                     (invalid-agent-state-transition-from condition)
                     (invalid-agent-state-transition-to condition)))))

(define-condition invalid-agent-run-transition (agent-runtime-error)
  ((run-id :initarg :run-id :reader invalid-agent-run-transition-run-id)
   (from :initarg :from :reader invalid-agent-run-transition-from)
   (to :initarg :to :reader invalid-agent-run-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid agent run ~S transition ~S -> ~S."
                     (invalid-agent-run-transition-run-id condition)
                     (invalid-agent-run-transition-from condition)
                     (invalid-agent-run-transition-to condition)))))

(define-condition unknown-agent-instance (agent-runtime-error)
  ((id :initarg :id :reader unknown-agent-instance-id))
  (:report (lambda (condition stream)
             (format stream "Unknown agent instance ~S."
                     (unknown-agent-instance-id condition)))))

(define-condition unknown-agent-run (agent-runtime-error)
  ((id :initarg :id :reader unknown-agent-run-id))
  (:report (lambda (condition stream)
             (format stream "Unknown agent run ~S."
                     (unknown-agent-run-id condition)))))

(define-condition invalid-agent-middleware (agent-runtime-error)
  ((reason :initarg :reason :reader invalid-agent-middleware-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent middleware: ~A"
                     (invalid-agent-middleware-reason condition)))))

(define-condition agent-runtime-recovery-error (agent-runtime-error)
  ((reason :initarg :reason :reader agent-runtime-recovery-error-reason))
  (:report (lambda (condition stream)
             (format stream "Agent runtime recovery failed: ~A"
                     (agent-runtime-recovery-error-reason condition)))))
