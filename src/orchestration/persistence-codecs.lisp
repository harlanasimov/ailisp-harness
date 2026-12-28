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
   :source-reference "orchestration-agent-group"
   :version 1
   :encoder #'agent-group-to-plist
   :decoder #'agent-group-from-plist
   :owner :orchestration
   :metadata (list :category :definition-snapshot
                   :definition-kind :agent-group
                   :description "Orchestration agent group normalized data")
   :replace t)
  (register-persistence-snapshot-codec
   registry
   :source-reference "orchestration-task-plan"
   :version 1
   :encoder #'task-plan-to-plist
   :decoder #'task-plan-from-plist
   :owner :orchestration
   :metadata (list :category :definition-snapshot
                   :definition-kind :task-plan
                   :description "Orchestration task plan normalized data")
   :replace t)
  (dolist (event-type '(:task :job :subagent :supervisor
                        :blackboard :handoff :agent-group :coordination-run
                        :agent-message :message :task-plan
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
