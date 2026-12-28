(in-package #:ailh-task)

;;; Task-owned persistence codec registrations

(defun %task-keyword-plist-p (value)
  (and (%plist-p value)
       (loop for (key nil) on value by #'cddr always (keywordp key))))

(defun %task-persistence-event-payload (payload)
  (unless (and (%task-keyword-plist-p payload) (%safe-data-p payload))
    (error 'invalid-task
           :reason (format nil "Task event payload must be a safe property list, got ~S."
                           payload)))
  (%copy-data payload))

(defun %task-snapshot-data (task)
  (check-type task task)
  (let ((data (task-to-plist task)))
    (unless (and (%task-keyword-plist-p data) (%safe-data-p data))
      (error 'invalid-task
             :reason "Task snapshot contains non-portable completion criteria or data."))
    (%copy-data data)))

(defun %task-snapshot-from-data (data)
  (unless (and (%task-keyword-plist-p data) (%safe-data-p data))
    (error 'invalid-task
           :reason (format nil "Task snapshot data must be a safe property list, got ~S."
                           data)))
  (task-from-plist data))

(defun register-task-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register task state snapshot and durable event codecs in REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "task-state"
   :version 1
   :encoder #'%task-snapshot-data
   :decoder #'%task-snapshot-from-data
   :owner :task
   :metadata (list :category :domain-snapshot
                   :entity-kind :task
                   :description "Task aggregate state snapshot")
   :replace t)
  (dolist (event-type '(:task/created
                        :task/ready
                        :task/started
                        :task/completed
                        :task/failed
                        :task/cancelled
                        :task/blocked))
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%task-persistence-event-payload
     :decoder #'%task-persistence-event-payload
     :owner :task
     :metadata (list :category :task-event)
     :replace t))
  registry)

(register-task-persistence-codecs (current-persistence-codec-registry))
