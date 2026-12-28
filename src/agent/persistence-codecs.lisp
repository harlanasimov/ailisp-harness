(in-package #:ailh-agent-runtime)

;;; Agent definition and RFC-0007 Run persistence codec registrations

(defun %agent-runtime-event-payload (payload)
  (unless (or (null payload)
              (and (listp payload)
                   (handler-case (progn (length payload) t)
                     (type-error () nil))
                   (evenp (length payload))
                   (loop for (key nil) on payload by #'cddr
                         always (keywordp key))))
    (error 'agent-definition-invalid
           :reason (format nil "Agent runtime event payload must be a property list, got ~S."
                           payload)))
  (copy-tree payload))

(defun register-agent-runtime-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register agent definition snapshot and runtime event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "agent-definition"
   :version 1
   :encoder #'agent-definition-data
   :decoder #'agent-definition-from-data
   :owner :agent-runtime
   :metadata (list :category :definition-snapshot
                   :definition-kind :agent
                   :description "Agent definition normalized data")
   :replace t)
  (dolist (event-type '(:agent/definition-registered
                        :agent/definition-version-registered
                        :run/created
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
                        :run/timed-out))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%agent-runtime-event-payload
     :decoder #'%agent-runtime-event-payload
     :owner :agent-runtime
     :metadata (list :category :agent-runtime-event)
     :replace t))
  registry)

(register-agent-runtime-persistence-codecs (current-persistence-codec-registry))
