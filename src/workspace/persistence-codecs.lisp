(in-package #:ailh-workspace)

;;; Workspace-owned persistence codec registrations

(defun %workspace-keyword-plist-p (value)
  (and (%plist-p value)
       (loop for (key nil) on value by #'cddr always (keywordp key))))

(defun %workspace-persistence-event-payload (payload)
  (unless (and (%workspace-keyword-plist-p payload) (%safe-data-p payload))
    (error 'invalid-workspace
           :reason (format nil "Workspace event payload must be a safe property list, got ~S."
                           payload)))
  (%copy-data payload))

(defun %workspace-snapshot-data (workspace)
  (check-type workspace workspace)
  (let ((data (workspace-to-plist workspace)))
    (unless (and (%workspace-keyword-plist-p data) (%safe-data-p data))
      (error 'invalid-workspace
             :reason "Workspace snapshot contains non-portable data."))
    (%copy-data data)))

(defun %workspace-snapshot-from-data (data)
  (unless (and (%workspace-keyword-plist-p data) (%safe-data-p data))
    (error 'invalid-workspace
           :reason (format nil "Workspace snapshot data must be a safe property list, got ~S."
                           data)))
  (workspace-from-plist data))

(defun register-workspace-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register workspace state snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "workspace-state"
   :version 1
   :encoder #'%workspace-snapshot-data
   :decoder #'%workspace-snapshot-from-data
   :owner :workspace
   :metadata (list :category :domain-snapshot
                   :entity-kind :workspace
                   :description "Workspace aggregate state snapshot")
   :replace t)
  (dolist (event-type '(:workspace/created
                        :workspace/activated
                        :workspace/suspended
                        :workspace/archived
                        :workspace/deleted))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%workspace-persistence-event-payload
     :decoder #'%workspace-persistence-event-payload
     :owner :workspace
     :metadata (list :category :workspace-event)
     :replace t))
  registry)

(register-workspace-persistence-codecs (current-persistence-codec-registry))
