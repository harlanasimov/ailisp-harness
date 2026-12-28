(in-package #:ailh-identity)

;;; Identity domain event contract registration

(defparameter +identity-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:identity-id :any :required-p nil)
             (:principal-id :any :required-p nil)
             (:tenant-id :any :required-p nil)
             (:delegation-id :any :required-p nil)
             (:credential-id :any :required-p nil)
             (:federation-id :any :required-p nil)
             (:subject-id :any :required-p nil)
             (:status :any :required-p nil)
             (:decision :any :required-p nil)
             (:trust-level :any :required-p nil)
             (:reasons :any :required-p nil)
             (:reason :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for RFC-0023 identity domain events.")

(defun register-identity-event-contracts
    (&optional (registry (current-event-catalog)))
  "Register identity, principal, tenant, delegation, trust, and federation
event descriptors in REGISTRY."
  (dolist (type +identity-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +identity-event-payload-schema+
     :metadata (list :category :identity-event
                     :owner :identity
                     :description
                     (format nil "RFC-0023 identity domain event ~S." type))
     :replace t))
  registry)

(register-identity-event-contracts)
