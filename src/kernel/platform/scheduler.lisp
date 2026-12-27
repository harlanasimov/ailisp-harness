(in-package #:ailh-platform)

(defclass scheduler-task ()
  ((name :initarg :name :initform "worker" :reader %scheduler-task-name)
   (function :initarg :function :reader %scheduler-task-function)
   (manual-p :initarg :manual-p :reader %scheduler-task-manual-p)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader %scheduler-task-cancellation-token)
   (cancelled-p :initform nil :accessor %scheduler-task-cancelled-p)
   (completed-p :initform nil :accessor %scheduler-task-completed-p)
   (result :initform nil :accessor %scheduler-task-result-slot)
   (error :initform nil :accessor %scheduler-task-error-slot)
   (thread :initform nil :accessor %scheduler-task-thread))
  (:documentation "Queued or completed task tracked by a platform scheduler."))

(defclass platform-scheduler ()
  ((name :initarg :name :initform "platform-scheduler" :reader %scheduler-name)
   (platform :initarg :platform :reader %scheduler-platform)
   (manual-p :initarg :manual-p :initform nil :reader %scheduler-manual-p)
   (lock :initarg :lock :reader %scheduler-lock)
   (tasks :initform '() :accessor %scheduler-tasks)
   (workers :initform '() :accessor %scheduler-workers)
   (stopped-p :initform nil :accessor %scheduler-stopped-p-slot))
  (:documentation "Abstract platform worker scheduler protocol object."))

(defun %make-platform-scheduler (platform name manual-p)
  (make-instance 'platform-scheduler
                 :name name
                 :platform platform
                 :manual-p manual-p
                 :lock (platform-make-lock platform :name (format nil "~A-lock" name))))

(defmethod make-platform-scheduler ((platform native-platform) &key (name "platform-scheduler"))
  (%make-platform-scheduler platform name nil))

(defmethod make-platform-scheduler ((platform fake-platform) &key (name "platform-scheduler"))
  (%make-platform-scheduler platform name t))

(defun scheduler-stopped-p (scheduler)
  "Return true when SCHEDULER has stopped."
  (check-type scheduler platform-scheduler)
  (call-with-platform-lock (%scheduler-lock scheduler)
    (lambda () (%scheduler-stopped-p-slot scheduler))))

(defun scheduler-pending-count (scheduler)
  "Return the number of pending tasks in SCHEDULER."
  (check-type scheduler platform-scheduler)
  (call-with-platform-lock (%scheduler-lock scheduler)
    (lambda ()
      (if (%scheduler-manual-p scheduler)
          (length (%scheduler-tasks scheduler))
          (count-if-not #'%scheduler-task-completed-p (%scheduler-workers scheduler))))))

(defun scheduler-worker-count (scheduler)
  "Return the number of worker threads in SCHEDULER."
  (check-type scheduler platform-scheduler)
  (call-with-platform-lock (%scheduler-lock scheduler)
    (lambda () (length (%scheduler-workers scheduler)))))

(defun %complete-scheduler-task (scheduler task result error)
  (call-with-platform-lock (%scheduler-lock scheduler)
    (lambda ()
      (setf (%scheduler-task-result-slot task) result
            (%scheduler-task-error-slot task) error
            (%scheduler-task-cancelled-p task)
            (and error (typep error 'platform-cancelled))
            (%scheduler-task-completed-p task) t)))
  task)

(defun %execute-scheduler-task (task)
  (let ((token (%scheduler-task-cancellation-token task))
        (result nil)
        (error nil))
    (handler-case
        (if (and token (cancellation-token-cancelled-p token))
            (setf error
                  (make-condition 'platform-cancelled
                                  :token token
                                  :cancellation-reason
                                  (or (cancellation-token-reason token)
                                      "Scheduled task was cancelled.")))
            (setf result (funcall (%scheduler-task-function task))))
      (error (condition)
        (setf error condition)))
    (values result error)))

(defun %run-scheduler-task-sync (scheduler task)
  (multiple-value-bind (result error) (%execute-scheduler-task task)
    (%complete-scheduler-task scheduler task result error)
    task))

(defun scheduler-submit (scheduler function &key (name "worker") cancellation-token)
  "Submit FUNCTION to SCHEDULER and return a SCHEDULER-TASK handle.

When CANCELLATION-TOKEN is supplied and already cancelled, FUNCTION is not
invoked and the task completes with PLATFORM-CANCELLED."
  (check-type scheduler platform-scheduler)
  (check-type cancellation-token (or null cancellation-token))
  (unless (functionp function)
    (invalid-platform-argument (format nil "Scheduler task must be callable, got ~S." function)))
  (let ((task (make-instance 'scheduler-task
                             :name name
                             :function function
                             :cancellation-token cancellation-token
                             :manual-p (%scheduler-manual-p scheduler))))
    (call-with-platform-lock (%scheduler-lock scheduler)
      (lambda ()
        (when (%scheduler-stopped-p-slot scheduler)
          (error 'platform-unavailable
                 :operation :scheduler-submit
                 :reason "Scheduler is stopped."))
        (if (%scheduler-manual-p scheduler)
            (setf (%scheduler-tasks scheduler)
                  (append (%scheduler-tasks scheduler) (list task)))
            (let ((thread
                    (platform-spawn (%scheduler-platform scheduler)
                                    (lambda ()
                                      (multiple-value-bind (result error)
                                          (%execute-scheduler-task task)
                                        (%complete-scheduler-task scheduler task result error)
                                        result))
                                    :name name)))
              (setf (%scheduler-task-thread task) thread
                    (%scheduler-workers scheduler)
                    (append (%scheduler-workers scheduler) (list task)))))))
    task))

(defun scheduler-run-once (scheduler)
  "Execute one queued manual task or return NIL."
  (check-type scheduler platform-scheduler)
  (let ((task
          (call-with-platform-lock (%scheduler-lock scheduler)
            (lambda ()
              (when (and (%scheduler-manual-p scheduler)
                         (%scheduler-tasks scheduler))
                (let ((first-task (first (%scheduler-tasks scheduler))))
                  (setf (%scheduler-tasks scheduler)
                        (rest (%scheduler-tasks scheduler)))
                  first-task))))))
    (when task
      (%run-scheduler-task-sync scheduler task))))

(defun scheduler-drain (scheduler)
  "Execute all queued manual tasks in FIFO order and return the count."
  (check-type scheduler platform-scheduler)
  (loop for task = (scheduler-run-once scheduler)
        while task
        count task))

(defun scheduler-task-cancelled-p (task)
  "Return true when TASK completed due to cancellation."
  (check-type task scheduler-task)
  (%scheduler-task-cancelled-p task))

(defun scheduler-task-completed-p (task)
  "Return true when TASK has completed."
  (check-type task scheduler-task)
  (%scheduler-task-completed-p task))

(defun scheduler-task-error (task)
  "Return the error recorded for TASK, or NIL."
  (check-type task scheduler-task)
  (%scheduler-task-error-slot task))

(defun scheduler-task-result (task)
  "Return TASK's result, signaling its recorded error when present."
  (check-type task scheduler-task)
  (let ((error (%scheduler-task-error-slot task)))
    (if error
        (error error)
        (%scheduler-task-result-slot task))))

(defun scheduler-wait (scheduler &key timeout)
  "Wait for submitted tasks, joining native workers and draining manual queues."
  (check-type scheduler platform-scheduler)
  (scheduler-drain scheduler)
  (let ((workers
          (call-with-platform-lock (%scheduler-lock scheduler)
            (lambda () (copy-list (%scheduler-workers scheduler))))))
    (dolist (task workers scheduler)
      (unless (%scheduler-task-completed-p task)
        (let ((thread (%scheduler-task-thread task)))
          (handler-case
              (platform-join (%scheduler-platform scheduler) thread :timeout timeout)
            (error (condition)
              (unless (%scheduler-task-completed-p task)
                (%complete-scheduler-task scheduler task nil condition))))))))
  scheduler)

(defun scheduler-stop (scheduler)
  "Wait for submitted tasks and prevent further submissions."
  (check-type scheduler platform-scheduler)
  (scheduler-wait scheduler)
  (call-with-platform-lock (%scheduler-lock scheduler)
    (lambda () (setf (%scheduler-stopped-p-slot scheduler) t)))
  scheduler)
