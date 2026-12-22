(in-package #:lisp-harness.control)

(define-condition control-plane-error (harness-error)
  ()
  (:documentation "Base condition for control-plane registration and inspection errors."))

(define-condition invalid-control-id (control-plane-error)
  ((reason :initarg :reason
           :reader invalid-control-id-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid control id: ~A"
                     (invalid-control-id-reason condition))))
  (:documentation "Signaled when a control registry id is not a non-empty symbol or string."))

(define-condition duplicate-control-entry (control-plane-error)
  ((kind :initarg :kind
         :reader duplicate-control-entry-kind)
   (id :initarg :id
       :reader duplicate-control-entry-id))
  (:report (lambda (condition stream)
             (format stream "A control entry of kind ~S with id ~S is already registered."
                     (duplicate-control-entry-kind condition)
                     (duplicate-control-entry-id condition))))
  (:documentation "Signaled when registering an id already present for a control entry kind."))

(define-condition unknown-control-entry (control-plane-error)
  ((kind :initarg :kind
         :reader unknown-control-entry-kind)
   (id :initarg :id
       :initform nil
       :reader unknown-control-entry-id))
  (:report (lambda (condition stream)
             (format stream "No control entry of kind ~S with id ~S."
                     (unknown-control-entry-kind condition)
                     (unknown-control-entry-id condition))))
  (:documentation "Signaled when a requested kernel, agent, store, or session is not found."))

(define-condition control-plane-missing (control-plane-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No default control plane is installed.")))
  (:documentation "Signaled when a control command needs the default control plane and none is set."))

(define-condition control-protocol-error (harness-error)
  ((reason :initarg :reason
           :reader control-protocol-error-reason)
   (code :initarg :code
         :initform :failed
         :reader control-protocol-error-code)
   (details :initarg :details
            :initform nil
            :reader control-protocol-error-details))
  (:report (lambda (condition stream)
             (format stream "~A" (control-protocol-error-reason condition))))
  (:documentation "Base condition for versioned control protocol and transport errors."))

(define-condition invalid-control-request (control-protocol-error)
  ()
  (:default-initargs :code :invalid-request)
  (:documentation "Signaled when a control request envelope, method, or parameters are invalid."))

(define-condition invalid-control-message (control-protocol-error)
  ()
  (:default-initargs :code :invalid-request)
  (:documentation "Signaled when a wire control message cannot be decoded safely."))

(define-condition unsupported-control-version (control-protocol-error)
  ((version :initarg :version
            :reader unsupported-control-version-version))
  (:default-initargs :code :unsupported-version)
  (:report (lambda (condition stream)
             (format stream "Unsupported control protocol version ~S."
                     (unsupported-control-version-version condition))))
  (:documentation "Signaled when a request declares an unsupported protocol version."))

(define-condition unauthorized-control-request (control-protocol-error)
  ()
  (:default-initargs :code :unauthorized)
  (:documentation "Signaled when a local control request lacks a valid auth token."))

(define-condition unknown-control-method (control-protocol-error)
  ((method :initarg :method
           :reader unknown-control-method-name))
  (:default-initargs :code :unknown-method)
  (:report (lambda (condition stream)
             (format stream "Unknown control protocol method ~S."
                     (unknown-control-method-name condition))))
  (:documentation "Signaled when a control request names an unsupported method."))

(define-condition invalid-control-cursor (control-protocol-error)
  ((cursor :initarg :cursor
           :reader invalid-control-cursor-value))
  (:default-initargs :code :invalid-cursor)
  (:report (lambda (condition stream)
             (format stream "Invalid control event cursor ~S."
                     (invalid-control-cursor-value condition))))
  (:documentation "Signaled when a follow cursor is malformed or ahead of the event stream."))

(define-condition control-resync-required (control-protocol-error)
  ((cursor :initarg :cursor
           :reader control-resync-required-cursor)
   (earliest :initarg :earliest
             :reader control-resync-required-earliest))
  (:default-initargs :code :resync-required)
  (:report (lambda (condition stream)
             (format stream "Cursor ~S is older than retained event sequence ~S; request a fresh snapshot."
                     (control-resync-required-cursor condition)
                     (control-resync-required-earliest condition))))
  (:documentation "Signaled when a client cursor predates the bounded event retention window."))

(define-condition unknown-approval-request (control-protocol-error)
  ((request-id :initarg :request-id
               :reader unknown-approval-request-id))
  (:default-initargs :code :unknown-approval)
  (:report (lambda (condition stream)
             (format stream "Unknown control approval request ~S."
                     (unknown-approval-request-id condition))))
  (:documentation "Signaled when approving or inspecting an unknown request id."))

(define-condition approval-already-decided (control-protocol-error)
  ((request-id :initarg :request-id
               :reader approval-already-decided-id)
   (status :initarg :status
           :reader approval-already-decided-status))
  (:default-initargs :code :approval-already-decided)
  (:report (lambda (condition stream)
             (format stream "Approval request ~S is already ~S."
                     (approval-already-decided-id condition)
                     (approval-already-decided-status condition))))
  (:documentation "Signaled when a decision targets an approval request already resolved."))

(define-condition unknown-question-request (control-protocol-error)
  ((request-id :initarg :request-id
               :reader unknown-question-request-id))
  (:default-initargs :code :unknown-question)
  (:report (lambda (condition stream)
             (format stream "Unknown control question request ~S."
                     (unknown-question-request-id condition))))
  (:documentation "Signaled when answering or inspecting an unknown question id."))

(define-condition question-already-answered (control-protocol-error)
  ((request-id :initarg :request-id
               :reader question-already-answered-id)
   (status :initarg :status
           :reader question-already-answered-status))
  (:default-initargs :code :question-already-answered)
  (:report (lambda (condition stream)
             (format stream "Question request ~S is already ~S."
                     (question-already-answered-id condition)
                     (question-already-answered-status condition))))
  (:documentation "Signaled when answering a question request already resolved."))

(define-condition control-wait-timeout (control-protocol-error)
  ((kind :initarg :kind
         :reader control-wait-timeout-kind)
   (id :initarg :id
       :reader control-wait-timeout-id))
  (:default-initargs :code :timeout)
  (:report (lambda (condition stream)
             (format stream "Timed out waiting for control ~A ~S."
                     (control-wait-timeout-kind condition)
                     (control-wait-timeout-id condition))))
  (:documentation "Signaled when a control host wait operation exceeds its timeout."))

(define-condition control-agent-busy (control-protocol-error)
  ((agent-id :initarg :agent-id
             :reader control-agent-busy-agent-id))
  (:default-initargs :code :agent-busy)
  (:report (lambda (condition stream)
             (format stream "Control agent ~S already has an active run."
                     (control-agent-busy-agent-id condition))))
  (:documentation "Signaled when prompting a control agent with an active run."))

(define-condition control-transport-unavailable (control-protocol-error)
  ((transport :initarg :transport
              :reader control-transport-unavailable-transport)
   (reason :initarg :reason
           :reader control-transport-unavailable-reason))
  (:default-initargs :code :transport-unavailable)
  (:report (lambda (condition stream)
             (format stream "Control transport ~A is unavailable: ~A"
                     (control-transport-unavailable-transport condition)
                     (control-transport-unavailable-reason condition))))
  (:documentation "Signaled when an optional local transport cannot be started."))

(define-condition control-host-missing (control-plane-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No default control host is installed.")))
  (:documentation "Signaled when a default-host protocol bridge is called without an installed host."))

(define-condition control-client-error (control-protocol-error)
  ()
  (:documentation "Base condition for local/remote control client failures."))

(define-condition control-client-transport-error (control-client-error)
  ()
  (:default-initargs :code :transport-error)
  (:documentation "Signaled when a control client cannot write/read its transport."))

(define-condition control-remote-error (control-client-error)
  ((response :initarg :response
             :reader control-remote-error-response))
  (:report (lambda (condition stream)
             (format stream "Remote control error [~A]: ~A"
                     (control-protocol-error-code condition)
                     (control-protocol-error-reason condition))))
  (:documentation "Signaled when a remote control host returns an :OK NIL response."))
