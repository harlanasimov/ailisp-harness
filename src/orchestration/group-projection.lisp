(in-package #:ailh-orchestration)

;;; Durable agent group projection and restore

;;; Durable projection and restore

(defun project-agent-groups (target)
  "Project durable agent-group snapshots from TARGET extension events in creation order."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :agent-group))
      (let* ((data (%copy-extension-data event))
             (snapshot (getf data :group))
             (id (or (getf data :group-id)
                     (and (%plist-p snapshot) (getf snapshot :id)))))
        (when (and id (%plist-p snapshot))
          (unless (nth-value 1 (gethash id by-id))
            (setf order (append order (list id))))
          (setf (gethash id by-id) (%copy-data snapshot)))))
    (mapcar (lambda (id) (gethash id by-id)) order)))

(defun project-agent-group (target group-id)
  "Project a durable agent-group plist for GROUP-ID, or NIL."
  (%validate-agent-group-id group-id "Agent group id")
  (find group-id (project-agent-groups target)
        :key (lambda (group) (getf group :id))
        :test #'equal))

(defun restore-agent-group (target group-id &key registry blackboard)
  "Restore GROUP-ID from TARGET extension events, optionally registering it and binding BLACKBOARD."
  (let ((data (project-agent-group target group-id)))
    (unless data
      (error 'unknown-agent-group :group-id group-id))
    (let ((group (agent-group-from-plist data
                                         :target target
                                         :blackboard blackboard)))
      (when registry
        (register-agent-group registry group))
      group)))

(defun restore-agent-groups (target &key registry blackboard)
  "Restore all projected agent groups from TARGET."
  (mapcar (lambda (data)
            (let ((group (agent-group-from-plist data
                                                 :target target
                                                 :blackboard blackboard)))
              (when registry
                (register-agent-group registry group))
              group))
          (project-agent-groups target)))
