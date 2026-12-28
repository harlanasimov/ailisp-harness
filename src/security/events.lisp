(in-package #:ailh-security)

;;; Security authorization, capability, and policy event contract registration

(defparameter +security-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:principal-id :any :required-p nil)
             (:tenant-id :any :required-p nil)
             (:action :any :required-p nil)
             (:resource :any :required-p nil)
             (:decision :any :required-p nil)
             (:reason :any :required-p nil)
             (:reason-codes :any :required-p nil)
             (:correlation-id :any :required-p nil)
             (:capability-id :any :required-p nil)
             (:delegation-id :any :required-p nil)
             (:policy-id :any :required-p nil)
             (:policy-version :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for RFC-0023 authorization, capability, and policy events.")

(defparameter +security-authorization-event-types+
  '(:authorization/requested
    :authorization/allowed
    :authorization/denied
    :authorization/approval-required
    :authorization/indeterminate)
  "RFC-0023 authorization decision event types.")

(defparameter +security-capability-event-types+
  '(:capability/issued
    :capability/validated
    :capability/denied
    :capability/revoked)
  "RFC-0023 capability lifecycle event types.")

(defparameter +security-policy-lifecycle-event-types+
  '(:policy/created
    :policy/updated
    :policy/published
    :policy/revoked)
  "RFC-0023 policy lifecycle event types (policy governance remains RFC-0024).")

(defparameter +security-event-types+
  (append +security-authorization-event-types+
          +security-capability-event-types+
          +security-policy-lifecycle-event-types+)
  "All RFC-0023 security authorization, capability, and policy event types.")

(defun register-security-event-contracts
    (&optional (registry (current-event-catalog)))
  "Register authorization, capability, and policy event descriptors in REGISTRY."
  (dolist (type +security-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +security-event-payload-schema+
     :metadata (list :category :security-event
                     :owner :security
                     :description
                     (format nil "RFC-0023 security event ~S." type))
     :replace t))
  registry)

(register-security-event-contracts)
