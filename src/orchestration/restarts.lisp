(in-package #:ailh-orchestration)

;;; RFC-0011 recovery restart operations

(defun retry-task-assignment (coordinator task-id &key agent-id reason)
  "Retry a task assignment; optionally reassign to AGENT-ID."
  (if agent-id
      (assign-task coordinator task-id agent-id)
      (retry-task coordinator task-id :reason reason)))

(defun reassign-task (coordinator task-id agent-id)
  "Reassign TASK-ID to AGENT-ID."
  (assign-task coordinator task-id agent-id))

(defun skip-optional-task (coordinator task-id &key reason)
  "Skip/cancel an optional TASK-ID."
  (cancel-task coordinator task-id (or reason "Optional task skipped.")))

(defun reduce-concurrency (scheduler &key max-concurrent)
  "Reduce SCHEDULER's concurrency limit to MAX-CONCURRENT or by one."
  (check-type scheduler orchestration-scheduler)
  (let* ((current (scheduler-max-concurrent scheduler))
         (target (or max-concurrent (max 1 (1- current)))))
    (unless (and (integerp target) (plusp target) (<= target current))
      (%scheduler-invalid
       (format nil "Reduced concurrency must be a positive integer not greater than ~D, got ~S."
               current target)))
    (setf (slot-value scheduler 'max-concurrent) target)
    scheduler))

(defun cancel-child-task (supervisor child-id &key reason)
  "Cancel CHILD-ID under SUPERVISOR."
  (supervisor-cancel-child supervisor child-id :reason reason))

(defun escalate-to-coordinator (coordinator message &key task-id reason)
  "Publish an escalation message to COORDINATOR and return it."
  (check-type coordinator orchestration-coordinator)
  (let ((escalation
          (make-orchestration-message
           :sender :supervisor
           :recipient (coordinator-id coordinator)
           :kind :escalation
           :task-id task-id
           :payload (list :reason reason
                          :message (if (%safe-data-p message)
                                       (%copy-data message)
                                       (princ-to-string message))))))
    (%coordinator-publish coordinator escalation)
    escalation))

(defun request-human-approval (coordinator task-id &key reason)
  "Publish a human-approval request for TASK-ID and return the request message."
  (check-type coordinator orchestration-coordinator)
  (let ((request
          (make-orchestration-message
           :sender (coordinator-id coordinator)
           :recipient :human
           :kind :request
           :task-id task-id
           :payload (list :action :human-approval
                          :task-id task-id
                          :reason reason))))
    (%coordinator-publish coordinator request)
    request))

(defun abort-coordination (coordinator &key reason)
  "Abort COORDINATOR and its active subtree."
  (coordinator-cancel coordinator :reason (or reason "Coordination aborted.")))
