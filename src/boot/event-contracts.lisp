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


(defparameter +rfc-runtime-event-types+
  '(:run/created
    :run/queued
    :run/started
    :run/step-started
    :run/step-completed
    :run/waiting
    :run/resumed
    :run/finalizing
    :run/cancelled
    :run/completed
    :run/failed
    :run/timed-out
    :tool/started
    :tool/completed
    :tool/failed
    :tool/approval-required
    :context/assembled
    :context/compacted
    :context/source-failed
    :context/snapshot-created
    :agent/handoff-requested
    :agent/handoff-accepted
    :agent/handoff-completed
    :agent/handoff-failed
    :agent/definition-registered
    :agent/definition-version-registered
    :session/created
    :session/activated
    :session/idle
    :session/closed
    :workspace/created
    :workspace/activated
    :workspace/suspended
    :workspace/archived
    :workspace/deleted
    :task/created
    :task/ready
    :task/started
    :task/completed
    :task/failed
    :task/cancelled
    :task/blocked
    :artifact/created
    :artifact/available
    :artifact/superseded
    :artifact/archived
    :artifact/deleted)
  "RFC-0007 and RFC-0009 runtime event types published through the Event Dispatcher.")

(defparameter +model-lifecycle-event-types+
  '(:model/request-started
    :model/request-completed
    :model/request-failed
    :model/stream-started
    :model/stream-completed
    :model/stream-cancelled)
  "Model lifecycle runtime event types with detailed payload schemas.")

(defparameter +model-lifecycle-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:request-id :string :required-p t)
             (:operation (:enum :complete :stream) :required-p t)
             (:status (:enum :started :completed :failed :cancelled)
              :required-p t)
             (:provider-id (:or :symbol :null) :required-p nil)
             (:model (:or :string :null) :required-p nil)
             (:finish-reason (:or :keyword :string :null) :required-p nil)
             (:attempt-count :integer :required-p nil)
             (:retry-count :integer :required-p nil)
             (:fallback-count :integer :required-p nil)
             (:usage (:or :null :plist) :required-p nil)
             (:usage-source (:or :keyword :string :null) :required-p nil)
             (:cost (:or :null :plist) :required-p nil)
             (:duration-seconds (:or :real :null) :required-p nil)
             (:stream-metrics (:or :null :plist) :required-p nil)
             (:trace-id (:or :string :null) :required-p nil)
             (:span-id (:or :string :null) :required-p nil)
             (:parent-span-id (:or :string :null) :required-p nil)
             (:correlation-id (:or :string :null) :required-p nil)
             (:session-id (:or :string :null) :required-p nil)
             (:agent-id (:or :string :null) :required-p nil)
             (:run-id (:or :string :null) :required-p nil)
             (:task-id (:or :string :null) :required-p nil)
             (:runtime-id (:or :string :null) :required-p nil)
             (:execution-status :keyword :required-p nil)
             (:uncertain-execution-p :boolean :required-p nil)
             (:error (:or :string :null) :required-p nil)
             (:error-category (:or :keyword :null) :required-p nil)
             (:error-code (:or :keyword :string :null) :required-p nil)
             (:redaction-applied-p :boolean :required-p t)
             (:metadata (:or :null :plist) :required-p nil)))
  "Detailed payload schema for model request/stream lifecycle events.")

(defun %register-model-lifecycle-event-contracts (registry)
  (dolist (type +model-lifecycle-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +model-lifecycle-event-payload-schema+
     :metadata (list :category :runtime-event
                     :owner :agent-runtime
                     :key-event-p t
                     :description
                     (format nil "Model request/stream lifecycle event ~S." type))
     :replace t)))

(defparameter +rfc-runtime-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:run-id :any :required-p nil)
             (:agent-id :any :required-p nil)
             (:definition-id :any :required-p nil)
             (:version :any :required-p nil)
             (:context-id :any :required-p nil)
             (:step-id :any :required-p nil)
             (:handoff-id :any :required-p nil)
             (:state :any :required-p nil)
             (:outcome :any :required-p nil)
             (:status :any :required-p nil)
             (:kind :any :required-p nil)
             (:sequence :any :required-p nil)
             (:usage :any :required-p nil)
             (:reason :any :required-p nil)
             (:result :any :required-p nil)
             (:result-reference :any :required-p nil)
             (:error :any :required-p nil)
             (:error-code :any :required-p nil)
             (:error-class :any :required-p nil)
             (:request :any :required-p nil)
             (:response :any :required-p nil)
             (:snapshot :any :required-p nil)
             (:snapshot-id :any :required-p nil)
             (:model :any :required-p nil)
             (:provider-id :any :required-p nil)
             (:tool-id :any :required-p nil)
             (:tool-call-id :any :required-p nil)
             (:source-name :any :required-p nil)
             (:parent-run-id :any :required-p nil)
             (:child-run-id :any :required-p nil)
             (:task-id :any :required-p nil)
             (:session-id :any :required-p nil)
             (:workspace-id :any :required-p nil)
             (:artifact-id :any :required-p nil)
             (:artifact-type :any :required-p nil)
             (:participants :any :required-p nil)
             (:agent-ids :any :required-p nil)
             (:run-ids :any :required-p nil)
             (:task-ids :any :required-p nil)
             (:workspace-ids :any :required-p nil)
             (:depends-on :any :required-p nil)
             (:result-ref :any :required-p nil)
             (:superseded-by :any :required-p nil)
             (:content-reference :any :required-p nil)
             (:integrity :any :required-p nil)
             (:provenance :any :required-p nil)
             (:owner :any :required-p nil)
             (:tenant-id :any :required-p nil)
             (:retention :any :required-p nil)
             (:retention-policy :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for RFC-0007/0009 runtime events; common identity fields are recognized while event-specific fields remain open.")

(defun %register-rfc-runtime-event-contracts (registry)
  (dolist (type +rfc-runtime-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +rfc-runtime-event-payload-schema+
     :metadata (list :category :runtime-event
                     :owner :agent-runtime
                     :key-event-p t
                     :description (format nil "RFC-0007/0009 runtime event ~S." type))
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
  (%register-rfc-runtime-event-contracts registry)
  (%register-model-lifecycle-event-contracts registry)
  registry)

(register-bootstrap-event-contracts)
