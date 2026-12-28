(in-package #:ailh-execution-core)

;;; Execution and isolation event contract registration (RFC-0012)

(defparameter +execution-event-types+
  '(:execution/requested
    :execution/authorized
    :execution/started
    :execution/waiting
    :execution/completed
    :execution/failed
    :execution/cancelled
    :execution/timed-out
    :execution/indeterminate)
  "RFC-0012 execution lifecycle event types.")

(defparameter +isolation-event-types+
  '(:isolation/prepared
    :isolation/violation
    :isolation/contained)
  "RFC-0012/RFC-0030 isolation boundary event types.")

(defparameter +execution-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:execution-id :any :required-p nil)
             (:request-id :any :required-p nil)
             (:session-id :any :required-p nil)
             (:backend-id :any :required-p nil)
             (:profile-id :any :required-p nil)
             (:profile-version :any :required-p nil)
             (:isolation-session-id :any :required-p nil)
             (:isolation-provider-id :any :required-p nil)
             (:isolation-level :any :required-p nil)
             (:principal-id :any :required-p nil)
             (:agent-id :any :required-p nil)
             (:task-id :any :required-p nil)
             (:run-id :any :required-p nil)
             (:capability-id :any :required-p nil)
             (:state :any :required-p nil)
             (:status :any :required-p nil)
             (:outcome :any :required-p nil)
             (:reason :any :required-p nil)
             (:error-code :any :required-p nil)
             (:error-message :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for execution and isolation lifecycle events.")

(defun register-execution-event-contracts
    (&optional (registry (current-event-catalog)))
  "Register execution and isolation event descriptors in REGISTRY."
  (dolist (type (append +execution-event-types+ +isolation-event-types+))
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +execution-event-payload-schema+
     :metadata (list :category :execution-event
                     :owner :execution
                     :description
                     (format nil "RFC-0012 execution/isolation event ~S." type))
     :replace t))
  registry)

(register-execution-event-contracts)
