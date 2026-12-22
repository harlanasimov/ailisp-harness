(in-package #:lisp-harness.orchestration)

;;; Task graph scheduler

(defclass <orchestration-scheduler> ()
  ((max-concurrent :initarg :max-concurrent :initform 1
                   :reader scheduler-max-concurrent)
   (policy :initarg :policy :initform :fifo :reader scheduler-policy)
   (history :initform '() :accessor %scheduler-history)
   (lock :initform (make-lock :name "orchestration-scheduler")
         :reader %scheduler-lock))
  (:documentation "Deterministic task-graph scheduler with bounded concurrency and priority policy."))

(defun %scheduler-invalid (reason)
  (error 'invalid-orchestration-scheduler :reason reason))

(defun make-orchestration-scheduler (&key (max-concurrent 1) (policy :fifo))
  "Create an <ORCHESTRATION-SCHEDULER> with bounded concurrency and policy."
  (unless (and (integerp max-concurrent) (plusp max-concurrent))
    (%scheduler-invalid
     (format nil "Scheduler max-concurrent must be a positive integer, got ~S."
             max-concurrent)))
  (unless (member policy '(:fifo :priority) :test #'eq)
    (%scheduler-invalid (format nil "Scheduler policy must be :FIFO or :PRIORITY, got ~S."
                                policy)))
  (make-instance '<orchestration-scheduler>
                 :max-concurrent max-concurrent
                 :policy policy))

(defun scheduler-history (scheduler)
  "Return a copy of SCHEDULER's completed wave history."
  (check-type scheduler <orchestration-scheduler>)
  (with-lock ((%scheduler-lock scheduler))
    (copy-tree (%scheduler-history scheduler))))

(defun %scheduler-task-priority (task)
  (let ((priority (getf (task-metadata task) :priority 0)))
    (if (realp priority) priority 0)))

(defun scheduler-plan (scheduler store &key limit)
  "Return ready tasks ordered according to SCHEDULER's policy.

LIMIT optionally caps the number of returned tasks."
  (check-type scheduler <orchestration-scheduler>)
  (check-type store <task-store>)
  (when (and limit (not (and (integerp limit) (>= limit 0))))
    (%scheduler-invalid
     (format nil "Scheduler plan limit must be NIL or a non-negative integer, got ~S."
             limit)))
  (let* ((ready (task-store-query store :ready-only t))
         (sorted (if (eq (scheduler-policy scheduler) :priority)
                     (stable-sort (copy-list ready)
                                  #'> :key #'%scheduler-task-priority)
                     (copy-list ready))))
    (if limit (subseq sorted 0 (min limit (length sorted))) sorted)))

(defun %scheduler-context (scheduler store task wave budget cancellation-token)
  (list :scheduler scheduler
        :store store
        :task task
        :task-id (task-id task)
        :wave wave
        :budget budget
        :cancellation-token cancellation-token))

(defun %scheduler-timeout-call (function)
  (handler-case
      (let ((outcome (funcall function)))
        (list :status :completed :result outcome :condition-text nil))
    (agent-cancelled (condition)
      (list :status :cancelled :result nil
            :condition-text (princ-to-string condition)))
    (tool-execution-cancelled (condition)
      (list :status :cancelled :result nil
            :condition-text (princ-to-string condition)))
    (orchestration-budget-exceeded (condition)
      (list :status :failed :result nil
            :condition-text (princ-to-string condition)
            :budget-exceeded-p t))
    (error (condition)
      (list :status :failed :result nil
            :condition-text (princ-to-string condition)))))

(defun %scheduler-cancelled-token-p (token)
  (and token (cancellation-token-cancelled-p token)))

(defun %scheduler-run-callbacks (scheduler store tasks function wave budget
                                 cancellation-token)
  (let* ((contexts
           (mapcar (lambda (task)
                     (let ((child-budget
                             (when budget
                               (budget-child
                                budget
                                :id (format nil "task-~A" (task-id task))
                                :name (format nil "Task ~A" (task-id task))))))
                       (cons task (%scheduler-context scheduler store task wave
                                                      child-budget
                                                      cancellation-token))))
                   tasks))
         (callables
           (mapcar (lambda (entry)
                     (let ((task (car entry))
                           (context (cdr entry)))
                       (lambda ()
                         (cons (task-id task)
                               (if (%scheduler-cancelled-token-p cancellation-token)
                                   (list :status :cancelled :result nil
                                         :condition-text "Orchestration cancelled.")
                                   (%scheduler-timeout-call
                                    (lambda ()
                                      (funcall function task context))))))))
                   contexts)))
    (if (and (> (scheduler-max-concurrent scheduler) 1)
             (> (length contexts) 1)
             (platform-threading-supported-p))
        (mapcar #'join-thread
                (mapcar (lambda (callback)
                          (spawn-thread callback :name "orchestration-task"))
                        callables))
        (mapcar #'funcall callables))))

(defun %scheduler-begin-task (store task)
  "Move TASK into an execution state before invoking its callback.

Legacy :PENDING/:IN_PROGRESS tasks retain the M35 behavior; RFC lifecycle tasks
are advanced through :CREATED -> :QUEUED -> :ASSIGNED -> :RUNNING."
  (labels ((advance (current status)
             (task-store-update store (task-id current)
                                :expected-revision (task-revision current)
                                :status status
                                :reason "scheduler-start")))
    (case (task-status task)
      ((:pending :in_progress)
       (advance task :in_progress))
      ((:running)
       task)
      ((:waiting :paused :assigned)
       (advance task :running))
      ((:created)
       (let* ((queued (advance task :queued))
              (assigned (advance queued :assigned)))
         (advance assigned :running)))
      ((:queued)
       (let ((assigned (advance task :assigned)))
         (advance assigned :running)))
      (otherwise
       (error 'invalid-task-transition
              :task-id (task-id task)
              :from (task-status task)
              :to :running)))))

(defun %scheduler-complete-task (store task result)
  (let* ((current (task-store-find store (task-id task)))
         (task-id (task-id current))
         (task-result
           (if (typep result '<task-result>)
               result
               (make-task-result :task-id task-id :status :completed
                                 :content result))))
    (task-store-update store task-id
                       :expected-revision (task-revision current)
                       :status :completed
                       :result task-result
                       :reason "scheduler-completed")))

(defun %scheduler-cancel-task (store task reason)
  (let ((current (task-store-find store (task-id task))))
    (task-store-cancel store (task-id current) :reason reason)))

(defun %scheduler-fail-task (store task condition-text budget-exceeded-p)
  (let* ((current (task-store-find store (task-id task)))
         (error-data (list :type (if budget-exceeded-p
                                     :budget-exceeded
                                     :task-execution-failed)
                           :message (or condition-text "Task execution failed.")
                           :budget-exceeded-p budget-exceeded-p)))
    (when (member (task-status current) '(:created :queued :assigned) :test #'eq)
      (setf current (%scheduler-begin-task store current)))
    (if (eq (task-status current) :running)
        (task-store-update store (task-id current)
                           :expected-revision (task-revision current)
                           :status :failed
                           :error error-data
                           :reason "scheduler-failed")
        (task-store-update store (task-id current)
                           :expected-revision (task-revision current)
                           :status :blocked
                           :error error-data
                           :reason "scheduler-failed"))))

(defun scheduler-run-wave (scheduler store function
                           &key budget cancellation-token (update-tasks t) (wave 0))
  "Execute at most SCHEDULER-MAX-CONCURRENT ready tasks and update task state.

FUNCTION is called as (funcall function task context). Context contains
:SCHEDULER, :STORE, :TASK, :TASK-ID, :WAVE, :BUDGET, and
:CANCELLATION-TOKEN. Returns a wave summary plist."
  (check-type scheduler <orchestration-scheduler>)
  (check-type store <task-store>)
  (unless (functionp function)
    (%scheduler-invalid (format nil "Scheduler task function must be a function, got ~S."
                                function)))
  (when (and budget (not (typep budget '<orchestration-budget>)))
    (%scheduler-invalid (format nil "Scheduler budget must be NIL or <ORCHESTRATION-BUDGET>, got ~S."
                                budget)))
  (when (and cancellation-token (not (typep cancellation-token '<cancellation-token>)))
    (%scheduler-invalid
     (format nil "Scheduler cancellation token must be NIL or <CANCELLATION-TOKEN>, got ~S."
             cancellation-token)))
  (let* ((cancelled-p (%scheduler-cancelled-token-p cancellation-token))
         (budget-expired-p (and budget (budget-expired-p budget)))
         (ready (scheduler-plan scheduler store
                                :limit (if (or cancelled-p budget-expired-p)
                                           nil
                                           (scheduler-max-concurrent scheduler))))
         (results '()))
    (cond
      ((null ready)
       (list :wave wave :scheduled 0 :results nil
             :cancelled-p cancelled-p :budget-exceeded-p budget-expired-p))
      ((or cancelled-p budget-expired-p)
       (let ((status (if cancelled-p :cancelled :blocked))
             (reason (if cancelled-p "Orchestration cancelled."
                         "Budget deadline expired.")))
         (dolist (task ready)
           (when update-tasks
             (handler-case
                 (if cancelled-p
                     (%scheduler-cancel-task store task reason)
                     (%scheduler-fail-task store task reason t))
               (error () nil)))
           (push (list :task-id (task-id task)
                       :status status
                       :result nil
                       :condition-text reason)
                 results))
         (let ((summary (list :wave wave :scheduled (length ready)
                              :results (nreverse results)
                              :cancelled-p cancelled-p
                              :budget-exceeded-p budget-expired-p)))
           (with-lock ((%scheduler-lock scheduler))
             (setf (%scheduler-history scheduler)
                   (append (%scheduler-history scheduler) (list summary))))
           summary)))
      (t
       (let ((running '()))
         (dolist (task ready)
           (let ((effective-task task)
                 (failed-result nil))
             (when update-tasks
               (handler-case
                   (setf effective-task
                         (%scheduler-begin-task store task))
                 (error (condition)
                   (setf failed-result
                         (list :task-id (task-id task)
                               :status :failed
                               :result nil
                               :condition-text (princ-to-string condition)
                               :task task)))))
             (if failed-result
                 (push failed-result results)
                 (push effective-task running))))
         (let* ((entries (nreverse running))
                (outcomes
                  (%scheduler-run-callbacks
                   scheduler store entries function wave
                   budget cancellation-token)))
           (dolist (outcome outcomes)
             (let* ((task-id (car outcome))
                    (data (cdr outcome))
                    (status (getf data :status))
                    (effective-task (find task-id entries
                                          :key #'task-id :test #'equal))
                    (condition-text (getf data :condition-text))
                    (final-task effective-task))
               (when (and update-tasks effective-task)
                 (handler-case
                     (setf final-task
                           (case status
                             (:completed
                              (%scheduler-complete-task
                               store effective-task (getf data :result)))
                             (:cancelled
                              (%scheduler-cancel-task
                               store effective-task
                               (or condition-text "Orchestration cancelled.")))
                             (t
                              (%scheduler-fail-task
                               store effective-task
                               condition-text
                               (getf data :budget-exceeded-p)))))
                   (error (condition)
                     (setf condition-text
                           (format nil "~A (status update failed: ~A)"
                                   (or condition-text "") condition)))))
               (push (list :task-id task-id
                           :status status
                           :result (%copy-data (getf data :result))
                           :condition-text condition-text
                           :budget-exceeded-p (getf data :budget-exceeded-p)
                           :task final-task)
                     results)))
           (let ((summary
                   (list :wave wave
                         :scheduled (length ready)
                         :results (nreverse results)
                         :cancelled-p
                         (or cancelled-p
                             (some (lambda (item)
                                     (eq (getf item :status) :cancelled))
                                   results))
                         :budget-exceeded-p
                         (or budget-expired-p
                             (some (lambda (item)
                                     (getf item :budget-exceeded-p))
                                   results)))))
             (with-lock ((%scheduler-lock scheduler))
               (setf (%scheduler-history scheduler)
                     (append (%scheduler-history scheduler) (list summary))))
             summary)))))))

(defun scheduler-run-task-graph (scheduler store function
                                 &key budget cancellation-token
                                   (max-waves nil max-waves-supplied-p)
                                   (update-tasks t))
  "Run ready task waves until the graph settles, cancels, or hits MAX-WAVES.

Returns a summary plist with :STATUS (:COMPLETED, :BLOCKED, :CANCELLED, or
:BUDGET-EXCEEDED), :WAVES, :RESULTS, and :REMAINING task ids."
  (check-type scheduler <orchestration-scheduler>)
  (check-type store <task-store>)
  (when (and max-waves-supplied-p max-waves
             (not (and (integerp max-waves) (plusp max-waves))))
    (%scheduler-invalid
     (format nil "Max waves must be NIL or a positive integer, got ~S." max-waves)))
  (let ((wave 0)
        (all-results '())
        (cancelled-p (%scheduler-cancelled-token-p cancellation-token))
        (budget-exceeded-p (and budget (budget-expired-p budget)))
        (stop nil))
    (loop while (and (not stop)
                     (or (null max-waves) (< wave max-waves)))
          do (let ((summary
                     (scheduler-run-wave scheduler store function
                                         :budget budget
                                         :cancellation-token cancellation-token
                                         :update-tasks update-tasks
                                         :wave wave)))
               (when (plusp (getf summary :scheduled))
                 (incf wave))
               (setf all-results
                     (append all-results (getf summary :results))
                     cancelled-p (or cancelled-p
                                     (getf summary :cancelled-p))
                     budget-exceeded-p (or budget-exceeded-p
                                           (getf summary :budget-exceeded-p)))
               (when (or (zerop (getf summary :scheduled))
                         cancelled-p budget-exceeded-p)
                 (setf stop t))))
    (let* ((tasks (task-store-tasks store))
           (remaining (loop for task in tasks
                            unless (task-terminal-status-p (task-status task))
                              collect (task-id task)))
           (status
             (cond
               (cancelled-p :cancelled)
               (budget-exceeded-p :budget-exceeded)
               ((some (lambda (task)
                        (eq (task-status task) :failed))
                      tasks)
                :failed)
               ((null remaining) :completed)
               (t :blocked))))
      (list :status status
            :waves wave
            :results all-results
            :remaining remaining
            :cancelled-p cancelled-p
            :budget-exceeded-p budget-exceeded-p))))
