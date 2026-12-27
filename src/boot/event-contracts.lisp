(in-package #:ailh-boot)

(defparameter +bootstrap-lifecycle-event-types+
  '(:plugin/discovered
    :plugin/registered
    :plugin/resolved
    :plugin/initialized
    :plugin/activated
    :plugin/started
    :plugin/deactivating
    :plugin/stopped
    :plugin/unloaded
    :plugin/failed
    :plugin/activation-blocked
    :plugin/waiting
    :plugin/degraded
    :plugin/recovered
    :plugin/upgraded
    :plugin/replaced
    :plugin/health-changed
    :plugin/unregistered)
  "Plugin lifecycle runtime event types published through the Event Dispatcher.")

(defparameter +bootstrap-lifecycle-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:plugin-id :keyword :required-p t)
             (:plugin-version (:or :string :null) :required-p t)
             (:state :keyword :required-p t)
             (:from-state (:or :keyword :null) :required-p nil)
             (:to-state (:or :keyword :null) :required-p nil)
             (:operation (:or :symbol :null) :required-p nil)
             (:condition :any :required-p nil)
             (:reason :any :required-p nil)
             (:data :any :required-p nil))))

(defun %register-bootstrap-lifecycle-event-contracts (registry)
  (dolist (type +bootstrap-lifecycle-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +bootstrap-lifecycle-event-payload-schema+
     :metadata (list :category :kernel-event
                     :owner :kernel
                     :key-event-p t
                     :description (format nil "Plugin lifecycle event ~S." type))
     :replace t)))

(defun register-bootstrap-event-contracts (&optional (registry (current-event-catalog)))
  "Register kernel dispatch event descriptors in REGISTRY."
  (register-event-type
   registry
   :type :kernel/service-available
   :version 1
   :dispatch-mode :emit
   :payload-schema
   '(:plist :allow-unknown-p t
     :fields ((:service-id :keyword :required-p t)
              (:contract-version (:or :string :null) :required-p t)
              (:owner (:or :keyword :null) :required-p t)
              (:state (:or :keyword :null) :required-p nil)))
   :metadata '(:category :kernel-event
               :owner :kernel
               :key-event-p t
               :description "Kernel service became available.")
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
              (:owner (:or :keyword :null) :required-p t)
              (:state (:or :keyword :null) :required-p nil)))
   :metadata '(:category :kernel-event
               :owner :kernel
               :key-event-p t
               :description "Kernel service became unavailable.")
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
   :metadata '(:category :kernel-event
               :owner :kernel
               :key-event-p t
               :description "Kernel service provider replacement rebound active consumers.")
   :replace t)
  (%register-bootstrap-lifecycle-event-contracts registry)
  registry)

(register-bootstrap-event-contracts)
