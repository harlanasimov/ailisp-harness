(in-package #:ailh-orchestration)

;;; Task lifecycle convenience actions over task-store

(defun task-store-queue (store task-id &key expected-revision reason)
  "Move TASK-ID to :QUEUED."
  (task-store-transition store task-id :queued
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-assign (store task-id &key agent-id expected-revision reason)
  "Move TASK-ID to :ASSIGNED and record AGENT-ID."
  (unless agent-id
    (%task-invalid "Task assignment requires a non-NIL agent id."))
  (task-store-update store task-id
                     :expected-revision (or expected-revision
                                            (let ((current (task-store-find store task-id)))
                                              (and current (task-revision current))))
                     :status :assigned
                     :assigned-agent-id agent-id
                     :reason reason))

(defun task-store-start (store task-id &key expected-revision reason)
  "Move TASK-ID to :RUNNING."
  (task-store-transition store task-id :running
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-wait (store task-id &key expected-revision reason)
  "Move TASK-ID to :WAITING."
  (task-store-transition store task-id :waiting
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-pause (store task-id &key expected-revision reason)
  "Move TASK-ID to :PAUSED."
  (task-store-transition store task-id :paused
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-resume (store task-id &key expected-revision reason)
  "Resume TASK-ID by moving :WAITING/:PAUSED back to :RUNNING."
  (task-store-transition store task-id :running
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-block (store task-id &key expected-revision reason)
  "Move TASK-ID to :BLOCKED."
  (task-store-transition store task-id :blocked
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-requeue (store task-id &key expected-revision reason)
  "Move a :BLOCKED task back to :QUEUED."
  (task-store-transition store task-id :queued
                         :expected-revision expected-revision
                         :reason reason))

(defun task-store-complete (store task-id result &key expected-revision reason)
  "Complete TASK-ID with a TASK-RESULT (or string/plist coerced to one)."
  (let ((normalized (%normalize-task-result task-id result)))
    (unless normalized
      (%task-invalid "Task completion requires a result."))
    (task-store-transition store task-id :completed
                           :expected-revision expected-revision
                           :reason reason
                           :result normalized)))

(defun task-store-fail (store task-id error &key expected-revision reason)
  "Fail TASK-ID while preserving a structured ERROR plist."
  (let ((normalized (%normalize-task-error error)))
    (unless normalized
      (%task-invalid "Task failure requires a structured error."))
    (task-store-transition store task-id :failed
                           :expected-revision expected-revision
                           :reason reason
                           :error normalized)))

(defun task-store-cancel (store task-id &key expected-revision reason error)
  "Cancel TASK-ID from any non-terminal state, auto-queueing :CREATED/:BLOCKED first."
  (let ((current (task-store-find store task-id)))
    (unless current
      (error 'unknown-task :task-id task-id))
    (when (member (task-status current) '(:created :blocked) :test #'eq)
      (setf current
            (task-store-update store task-id
                               :expected-revision (or expected-revision
                                                      (task-revision current))
                               :status :queued
                               :reason reason)))
    (let ((arguments (list :expected-revision (task-revision current)
                           :status :cancelled
                           :reason reason)))
      (when error
        (setf arguments (append arguments (list :error error))))
      (apply #'task-store-update store task-id arguments))))
