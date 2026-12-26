(in-package #:ailh-agent-lifecycle)

;;; Agent lifecycle persistence codec registrations

(defun %agent-lifecycle-event-payload (payload)
  (unless (or (null payload)
              (and (listp payload)
                   (handler-case (progn (length payload) t)
                     (type-error () nil))
                   (evenp (length payload))
                   (loop for (key nil) on payload by #'cddr
                         always (keywordp key))))
    (error 'invalid-agent-definition
           :reason (format nil "Agent lifecycle event payload must be a property list, got ~S."
                           payload)))
  (copy-tree payload))

(defun register-agent-lifecycle-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register agent definition snapshot and lifecycle event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "agent-definition"
   :version 1
   :encoder #'agent-definition-data
   :decoder #'agent-definition-from-data
   :owner :agent-lifecycle
   :metadata (list :category :definition-snapshot
                   :definition-kind :agent
                   :description "Agent definition normalized data")
   :replace t)
  (dolist (event-type '(:agent-definition-registered
                        :agent-instance-created
                        :agent-instance-disposed
                        :run-queued
                        :run-checkpoint
                        :run-recovered
                        :run-started
                        :run-paused
                        :run-pause-requested
                        :run-resumed
                        :run-completed
                        :run-cancelled
                        :run-failed))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%agent-lifecycle-event-payload
     :decoder #'%agent-lifecycle-event-payload
     :owner :agent-lifecycle
     :metadata (list :category :agent-lifecycle-event)
     :replace t))
  registry)

(register-agent-lifecycle-persistence-codecs (current-persistence-codec-registry))
