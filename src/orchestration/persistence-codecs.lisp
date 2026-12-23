(in-package #:ailh-orchestration)

;;; Orchestration persistence codec registrations

(defun %orchestration-persistence-event-payload (payload)
  (unless (or (null payload) (%plist-p payload))
    (error 'invalid-orchestration-target
           :reason (format nil "Orchestration event payload must be a property list, got ~S."
                           payload)))
  (%copy-data payload))

(defun register-orchestration-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register orchestration definition snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "orchestration-agent-descriptor"
   :version 1
   :encoder #'agent-descriptor-data
   :decoder #'agent-descriptor-from-data
   :owner :orchestration
   :metadata (list :category :definition-snapshot
                   :definition-kind :agent
                   :description "Orchestration agent descriptor normalized data")
   :replace t)
  (register-persistence-snapshot-codec
   registry
   :source-reference "orchestration-workflow-version"
   :version 1
   :encoder #'workflow-version-data
   :decoder #'workflow-version-from-data
   :owner :orchestration
   :metadata (list :category :definition-snapshot
                   :definition-kind :workflow
                   :description "Workflow version normalized data")
   :replace t)
  (dolist (event-type '(:task :job :subagent :supervisor :workflow :workflow-version
                        :blackboard :handoff :agent-group :coordination-run
                        :todo-write :plan-mode :goal))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%orchestration-persistence-event-payload
     :decoder #'%orchestration-persistence-event-payload
     :owner :orchestration
     :metadata (list :category :orchestration-event)
     :replace t))
  registry)

(register-orchestration-persistence-codecs (current-persistence-codec-registry))
