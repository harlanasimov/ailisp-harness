(in-package #:ailh-agent-runtime)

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

(define-condition agent-disposed (agent-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Agent has been disposed.")))
  (:documentation "Signaled when an operation is attempted on a disposed agent."))

(define-condition agent-cancelled (agent-error)
  ((reason :initarg :reason
           :initform "Agent run was cancelled."
           :reader agent-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Agent run cancelled: ~A"
                     (agent-cancelled-reason condition))))
  (:documentation "Signaled internally when a cancellation token stops an agent run."))

(define-condition agent-paused (agent-error)
  ((reason :initarg :reason
           :initform "Agent run paused."
           :reader agent-paused-reason))
  (:report (lambda (condition stream)
             (format stream "Agent run paused: ~A"
                     (agent-paused-reason condition))))
  (:documentation "Signaled internally when a cooperative pause request is observed at a safe point."))

(define-condition invalid-agent-hook (agent-error)
  ((reason :initarg :reason
           :reader invalid-agent-hook-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent hook: ~A"
                     (invalid-agent-hook-reason condition))))
  (:documentation "Signaled when an agent hook returns or is configured with an invalid value."))

(define-condition session-log-error (agent-error)
  ()
  (:documentation "Base condition for session event and session log errors."))

(define-condition invalid-session-event (session-log-error)
  ((reason :initarg :reason
           :reader invalid-session-event-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session event: ~A"
                     (invalid-session-event-reason condition))))
  (:documentation "Signaled when a session event is malformed."))

(define-condition invalid-session-log (session-log-error)
  ((reason :initarg :reason
           :reader invalid-session-log-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid session log: ~A"
                     (invalid-session-log-reason condition))))
  (:documentation "Signaled when a session log fails structural validation."))

(define-condition session-log-frozen (session-log-error)
  ((operation :initarg :operation
              :reader session-log-frozen-operation))
  (:report (lambda (condition stream)
             (format stream "Session log is frozen; cannot ~A."
                     (session-log-frozen-operation condition))))
  (:documentation "Signaled when mutation is attempted on a frozen session log."))

(define-condition session-replayed-condition (error)
  ((type-name :initarg :type-name
              :reader session-replayed-condition-type-name)
   (message :initarg :message
            :reader session-replayed-condition-message)
   (metadata :initarg :metadata
             :initform nil
             :reader session-replayed-condition-metadata))
  (:report (lambda (condition stream)
             (format stream "[~A] ~A"
                     (session-replayed-condition-type-name condition)
                     (session-replayed-condition-message condition))))
  (:documentation "Reconstructed error associated with a replayed event or trace step.

Serialized conditions retain their original condition type name and report text;
the original condition object cannot be reconstructed portably."))


(define-condition agent-lifecycle-error (harness-error)
  ()
  (:documentation "Base condition for agent definition registry and runtime errors."))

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
