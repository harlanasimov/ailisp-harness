(in-package #:ailh-boot)

(defun register-bootstrap-event-contracts (&optional (registry (current-event-registry)))
  "Register key kernel dispatch event descriptors in REGISTRY."
  (register-event-type
   registry
   :type :kernel/service-available
   :version 1
   :dispatch-mode :emit
   :payload-schema
   '(:plist :allow-unknown-p t
     :fields ((:service-id :keyword :required-p t)
              (:contract-version (:or :string :null) :required-p t)
              (:owner (:or :keyword :null) :required-p t)))
   :metadata '(:category :kernel-event :owner :kernel :key-event-p t)
   :replace t)
  (register-event-type
   registry
   :type :kernel/service-unavailable
   :version 1
   :dispatch-mode :emit
   :payload-schema
   '(:plist :allow-unknown-p t
     :fields ((:service-id :keyword :required-p t)
              (:contract-version (:or :string :null) :required-p t)
              (:owner (:or :keyword :null) :required-p t)))
   :metadata '(:category :kernel-event :owner :kernel :key-event-p t)
   :replace t)
  (register-event-type
   registry
   :type :kernel/service-rebound
   :version 1
   :dispatch-mode :emit
   :payload-schema
   '(:plist :allow-unknown-p t
     :fields ((:service-id :keyword :required-p t)
              (:contract-version (:or :string :null) :required-p t)
              (:previous-provider :keyword :required-p t)
              (:provider :keyword :required-p t)
              (:consumer-ids :list :required-p t)))
   :metadata '(:category :kernel-event :owner :kernel :key-event-p t)
   :replace t)
  registry)

(register-bootstrap-event-contracts)
