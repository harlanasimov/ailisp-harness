(in-package #:ailh-workflow)

;;; Workflow persistence codec registrations

(defun %workflow-persistence-event-payload (payload)
  (unless (or (null payload) (%plist-p payload))
    (error 'invalid-orchestration-target
           :reason (format nil "Workflow event payload must be a property list, got ~S."
                           payload)))
  (%copy-data payload))

(defun register-workflow-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register workflow definition snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   ;; Retain the historical source reference so existing snapshots stay readable.
   :source-reference "orchestration-workflow-version"
   :version 1
   :encoder #'workflow-version-data
   :decoder #'workflow-version-from-data
   :owner :workflow
   :metadata (list :category :definition-snapshot
                   :definition-kind :workflow
                   :description "Workflow version normalized data")
   :replace t)
  (dolist (event-type '(:workflow :workflow-version))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%workflow-persistence-event-payload
     :decoder #'%workflow-persistence-event-payload
     :owner :workflow
     :metadata (list :category :workflow-event)
     :replace t))
  registry)

(register-workflow-persistence-codecs (current-persistence-codec-registry))
