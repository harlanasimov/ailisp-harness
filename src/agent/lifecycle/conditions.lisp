(in-package #:ailh-agent-lifecycle)

(define-condition agent-lifecycle-error (harness-error)
  ()
  (:documentation "Base condition for agent runtime manager errors."))

(define-condition agent-definition-invalid (agent-lifecycle-error)
  ((definition-id :initarg :definition-id
                  :initform nil
                  :reader agent-definition-invalid-definition-id)
   (reason :initarg :reason
           :initform nil
           :reader agent-definition-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent definition~@[ ~S~]: ~A"
                     (agent-definition-invalid-definition-id condition)
                     (or (agent-definition-invalid-reason condition)
                         "unspecified validation failure"))))
  (:documentation "RFC-0009 condition: agent definition data or configuration is invalid."))

(define-condition invalid-agent-definition (agent-definition-invalid)
  ()
  (:documentation "Legacy alias condition for invalid agent definition or configuration."))

(defun invalid-agent-definition-reason (condition)
  "Return CONDITION's validation reason."
  (agent-definition-invalid-reason condition))

(define-condition agent-definition-version-conflict (agent-lifecycle-error)
  ((id :initarg :id :initform nil
      :reader agent-definition-version-conflict-id)
   (version :initarg :version :initform nil
            :reader agent-definition-version-conflict-version))
  (:report (lambda (condition stream)
             (format stream "Agent definition ~S version ~A conflicts with an existing definition."
                     (agent-definition-version-conflict-id condition)
                     (agent-definition-version-conflict-version condition))))
  (:documentation "RFC-0009 condition: agent definition id/version conflicts with existing content."))

(define-condition agent-definition-conflict (agent-definition-version-conflict)
  ()
  (:documentation "Legacy alias condition for agent definition id/version conflicts."))

(defun agent-definition-conflict-id (condition)
  (agent-definition-version-conflict-id condition))

(defun agent-definition-conflict-version (condition)
  (agent-definition-version-conflict-version condition))

(define-condition agent-definition-not-found (agent-lifecycle-error)
  ((id :initarg :id :initform nil
      :reader agent-definition-not-found-id)
   (version :initarg :version :initform nil
            :reader agent-definition-not-found-version))
  (:report (lambda (condition stream)
             (format stream "No agent definition registered for id ~S~@[ version ~A~]."
                     (agent-definition-not-found-id condition)
                     (agent-definition-not-found-version condition))))
  (:documentation "RFC-0009 condition: referenced agent definition is not registered."))

(define-condition unknown-agent-definition (agent-definition-not-found)
  ()
  (:documentation "Legacy alias condition for unregistered agent definitions."))

(defun unknown-agent-definition-id (condition)
  (agent-definition-not-found-id condition))

(defun unknown-agent-definition-version (condition)
  (agent-definition-not-found-version condition))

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
  (:documentation "Requested legacy agent run status transition is not allowed."))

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
  (:documentation "Referenced legacy agent run is not registered."))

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

(define-condition agent-checkpoint-error (agent-lifecycle-error)
  ((reason :initarg :reason :initform nil :reader agent-checkpoint-error-reason)
   (run-id :initarg :run-id :initform nil :reader agent-checkpoint-error-run-id))
  (:report (lambda (condition stream)
             (format stream "Agent checkpoint/recovery failure~@[ for Run ~A~]: ~A"
                     (agent-checkpoint-error-run-id condition)
                     (or (agent-checkpoint-error-reason condition)
                         "checkpoint operation failed"))))
  (:documentation "RFC-0009 condition for checkpoint/recovery record failures."))

(define-condition agent-middleware-error (agent-lifecycle-error)
  ((phase :initarg :phase :initform nil :reader agent-middleware-error-phase)
   (reason :initarg :reason :initform nil :reader agent-middleware-error-reason))
  (:report (lambda (condition stream)
             (format stream "Agent middleware/hook ~S failed: ~A"
                     (agent-middleware-error-phase condition)
                     (or (agent-middleware-error-reason condition)
                         "middleware failure"))))
  (:documentation "RFC-0009 condition for middleware/hook failures."))
