(in-package #:ailh-recovery)

;;; Recovery-owned persistence event codec

(defun %recovery-event-payload (payload)
  (unless (or (null payload) (%proper-plist-p payload))
    (error 'invalid-persistence-codec
           :reason (format nil "Recovery event payload must be a property list, got ~S."
                           payload)))
  (copy-tree payload))

(register-persistence-event-codec
 (current-persistence-codec-registry)
 :type :recovery.action
 :version 1
 :encoder #'%recovery-event-payload
 :decoder #'%recovery-event-payload
 :owner :recovery
 :metadata (list :category :recovery-event)
 :replace t)
