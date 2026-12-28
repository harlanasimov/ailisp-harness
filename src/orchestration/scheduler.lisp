(in-package #:ailh-orchestration)

;;; Task graph scheduler

(defclass orchestration-scheduler ()
  ((max-concurrent :initarg :max-concurrent :initform 1
                   :reader scheduler-max-concurrent)
   (max-concurrent-per-agent :initarg :max-concurrent-per-agent
                             :initform nil
                             :reader scheduler-max-concurrent-per-agent)
   (policy :initarg :policy :initform :fifo :reader scheduler-policy)
   (agent-capabilities :initarg :agent-capabilities :initform nil
                       :reader %scheduler-agent-capabilities)
   (available-capabilities :initarg :available-capabilities :initform nil
                           :reader %scheduler-available-capabilities)
   (resource-limits :initarg :resource-limits :initform nil
                    :reader %scheduler-resource-limits)
   (history :initform '() :accessor %scheduler-history)
   (lock :initform (make-lock :name "orchestration-scheduler")
         :reader %scheduler-lock))
  (:documentation "Deterministic task-graph scheduler with bounded concurrency and policy."))

(defun %scheduler-invalid (reason)
  (error 'invalid-orchestration-scheduler :reason reason))

(defun %scheduler-normalize-policy (policy)
  (case policy
    (:fifo :fifo)
    (:priority :priority)
    (:priority-based :priority)
    (:deadline :deadline)
    (:deadline-aware :deadline)
    (:capability :capability)
    (:capability-based :capability)
    (:resource :resource)
    (:resource-aware :resource)
    (otherwise nil)))

(defun %scheduler-validate-capabilities-plist (value description)
  (unless (or (null value) (%plist-p value))
    (%scheduler-invalid
     (format nil "~A must be NIL or a plist of agent id to capability list, got ~S."
             description value)))
  (when value
    (loop for (agent-id capabilities) on value by #'cddr
          do (unless (and agent-id (symbolp agent-id))
               (%scheduler-invalid
                (format nil "~A agent id ~S must be a non-NIL symbol." description agent-id)))
             (unless (and (%proper-list-p capabilities)
                          (every (lambda (capability)
                                   (and capability (symbolp capability)))
                                 capabilities))
               (%scheduler-invalid
                (format nil "~A capabilities for ~S must be a symbol list, got ~S."
                        description agent-id capabilities))))))

(defun make-orchestration-scheduler (&key (max-concurrent 1)
                                          (max-concurrent-per-agent nil)
                                          (policy :fifo)
                                          agent-capabilities
                                          available-capabilities
                                          resource-limits)
  "Create an ORCHESTRATION-SCHEDULER with bounded concurrency and policy.

POLICY is :FIFO, :PRIORITY, :DEADLINE, :CAPABILITY, or :RESOURCE (and their
-BASED/-AWARE RFC aliases)."
  (unless (and (integerp max-concurrent) (plusp max-concurrent))
    (%scheduler-invalid
     (format nil "Scheduler max-concurrent must be a positive integer, got ~S."
             max-concurrent)))
  (when (and max-concurrent-per-agent
             (not (and (integerp max-concurrent-per-agent)
                       (plusp max-concurrent-per-agent))))
    (%scheduler-invalid
     (format nil "Scheduler max-concurrent-per-agent must be NIL or a positive integer, got ~S."
             max-concurrent-per-agent)))
  (let ((normalized-policy (%scheduler-normalize-policy policy)))
    (unless normalized-policy
      (%scheduler-invalid
       (format nil "Scheduler policy must be one of :FIFO, :PRIORITY, :DEADLINE, :CAPABILITY, or :RESOURCE, got ~S."
               policy)))
    (%scheduler-validate-capabilities-plist agent-capabilities
                                            "Scheduler agent-capabilities")
    (unless (or (null available-capabilities)
                (and (%proper-list-p available-capabilities)
                     (every (lambda (capability)
                              (and capability (symbolp capability)))
                            available-capabilities)))
      (%scheduler-invalid
       (format nil "Scheduler available-capabilities must be a symbol list, got ~S."
               available-capabilities)))
    (when resource-limits
      (%validate-metadata resource-limits
                          (lambda (reason) (%scheduler-invalid reason)))
      (%require-safe-data resource-limits "Scheduler resource-limits"
                          (lambda (reason) (%scheduler-invalid reason))))
    (make-instance 'orchestration-scheduler
                   :max-concurrent max-concurrent
                   :max-concurrent-per-agent max-concurrent-per-agent
                   :policy normalized-policy
                   :agent-capabilities (%copy-data agent-capabilities)
                   :available-capabilities (copy-list available-capabilities)
                   :resource-limits (%copy-data resource-limits))))

(defun scheduler-history (scheduler)
  "Return a copy of SCHEDULER's completed wave history."
  (check-type scheduler orchestration-scheduler)
  (with-lock ((%scheduler-lock scheduler))
    (copy-tree (%scheduler-history scheduler))))

(defun %scheduler-task-priority (task)
  (let ((priority (getf (task-metadata task) :priority 0)))
    (if (realp priority) priority 0)))

(defun %scheduler-task-required-capabilities (task)
  (let ((metadata (task-metadata task)))
    (let ((value (or (getf metadata :required-capabilities)
                     (getf metadata :capabilities))))
      (cond
        ((null value) nil)
        ((and (symbolp value) value) (list value))
        ((and (%proper-list-p value)
              (every (lambda (item) (and item (symbolp item))) value))
         value)
        (t nil)))))

(defun %scheduler-task-resource-requirements (task)
  (let ((value (or (getf (task-metadata task) :resource-requirements)
                   (getf (task-metadata task) :resources))))
    (cond
      ((null value) nil)
      ((typep value 'task-resource-requirements) value)
      ((%plist-p value) (%copy-data value))
      (t nil))))

(defun %scheduler-task-capability-eligible-p (scheduler task)
  (let ((required (%scheduler-task-required-capabilities task))
        (agent-id (task-assigned-agent-id task))
        (agent-capabilities (%scheduler-agent-capabilities scheduler))
        (available (%scheduler-available-capabilities scheduler)))
    (if (null required)
        t
        (cond
          ((and agent-capabilities agent-id
                (%plist-has-key-p agent-capabilities agent-id))
           (let ((capabilities (getf agent-capabilities agent-id)))
             (every (lambda (capability)
                      (member capability capabilities :test #'eq))
                    required)))
          (available
           (every (lambda (capability)
                    (member capability available :test #'eq))
                  required))
          (t t)))))

(defun %scheduler-resource-value (requirements key)
  (if (typep requirements 'task-resource-requirements)
      (funcall (ecase key
                 (:model-class #'task-resource-requirements-model-class)
                 (:max-model-concurrency
                  #'task-resource-requirements-max-model-concurrency)
                 (:max-tool-concurrency
                  #'task-resource-requirements-max-tool-concurrency)
                 (:memory-budget #'task-resource-requirements-memory-budget)
                 (:execution-profile
                  #'task-resource-requirements-execution-profile)
                 (:timeout #'task-resource-requirements-timeout)
                 (:network-access #'task-resource-requirements-network-access))
               requirements)
      (getf requirements key)))

(defun %scheduler-task-resource-eligible-p (scheduler task)
  (let ((limits (%scheduler-resource-limits scheduler))
        (requirements (%scheduler-task-resource-requirements task)))
    (if (or (null limits) (null requirements))
        t
        (let ((model-class (%scheduler-resource-value requirements :model-class))
              (allowed-models (or (getf limits :model-classes)
                                  (getf limits :allowed-model-classes)))
              (allowed-profiles (or (getf limits :execution-profiles)
                                    (getf limits :allowed-execution-profiles)))
              (network (getf limits :network-access)))
          (and
           (or (null model-class) (null allowed-models)
               (member model-class allowed-models :test #'eq))
           (or (null (%scheduler-resource-value requirements :execution-profile))
               (null allowed-profiles)
               (member (%scheduler-resource-value requirements :execution-profile)
                       allowed-profiles :test #'eq))
           (let ((required (%scheduler-resource-value
                            requirements :max-model-concurrency))
                 (limit (getf limits :max-model-concurrency)))
             (or (null required) (null limit) (<= required limit)))
           (let ((required (%scheduler-resource-value
                            requirements :max-tool-concurrency))
                 (limit (getf limits :max-tool-concurrency)))
             (or (null required) (null limit) (<= required limit)))
           (let ((required (%scheduler-resource-value requirements :memory-budget))
                 (limit (getf limits :memory-budget)))
             (or (null required) (null limit) (<= required limit)))
           (let ((required (%scheduler-resource-value requirements :timeout))
                 (limit (getf limits :timeout)))
             (or (null required) (null limit) (<= required limit)))
           (let ((required (%scheduler-resource-value requirements :network-access)))
             (or (null network)
                 (and (eq network :deny)
                      (member required '(nil :deny) :test #'eq))
                 (and (eq network :restricted)
                      (member required '(nil :deny :restricted) :test #'eq))
                 (not (member network '(:deny :restricted) :test #'eq)))))))))

(defun %scheduler-eligible-tasks (scheduler tasks)
  (remove-if-not (lambda (task)
                   (and (%scheduler-task-capability-eligible-p scheduler task)
                        (%scheduler-task-resource-eligible-p scheduler task)))
                 tasks))

(defun %scheduler-sort-tasks (scheduler tasks)
  (case (scheduler-policy scheduler)
    (:priority
     (stable-sort (copy-list tasks) #'> :key #'%scheduler-task-priority))
    (:deadline
     (stable-sort (copy-list tasks)
                  (lambda (left right)
                    (let ((left-deadline (or (task-deadline left)
                                             most-positive-double-float))
                          (right-deadline (or (task-deadline right)
                                              most-positive-double-float)))
                      (cond
                        ((< left-deadline right-deadline) t)
                        ((> left-deadline right-deadline) nil)
                        (t (> (%scheduler-task-priority left)
                              (%scheduler-task-priority right))))))))
    ((:capability :resource)
     (stable-sort (copy-list tasks)
                  (lambda (left right)
                    (let ((left-caps (length (%scheduler-task-required-capabilities left)))
                          (right-caps (length (%scheduler-task-required-capabilities right))))
                      (cond
                        ((> left-caps right-caps) t)
                        ((< left-caps right-caps) nil)
                        (t (> (%scheduler-task-priority left)
                              (%scheduler-task-priority right))))))))
    (otherwise (copy-list tasks))))

(defun %scheduler-apply-per-agent-limit (scheduler tasks)
  (let ((limit (scheduler-max-concurrent-per-agent scheduler)))
    (if (null limit)
        tasks
        (let ((counts (make-hash-table :test #'equal))
              (accepted '()))
          (dolist (task tasks)
            (let* ((agent-id (or (task-assigned-agent-id task) :unassigned))
                   (count (gethash agent-id counts 0)))
              (when (< count limit)
                (setf (gethash agent-id counts) (1+ count))
                (setf accepted (append accepted (list task))))))
          accepted))))

(defun scheduler-plan (scheduler store &key limit)
  "Return ready tasks ordered according to SCHEDULER's policy.

LIMIT optionally caps the number of returned tasks."
  (check-type scheduler orchestration-scheduler)
  (check-type store task-store)
  (when (and limit (not (and (integerp limit) (>= limit 0))))
    (%scheduler-invalid
     (format nil "Scheduler plan limit must be NIL or a non-negative integer, got ~S."
             limit)))
  (let* ((ready (task-store-query store :ready-only t))
         (eligible (%scheduler-eligible-tasks scheduler ready))
         (sorted (%scheduler-sort-tasks scheduler eligible))
         (bounded (%scheduler-apply-per-agent-limit scheduler sorted)))
    (if limit (subseq bounded 0 (min limit (length bounded))) bounded)))

(defun %scheduler-context (scheduler store task wave budget cancellation-token)
  (list :scheduler scheduler
        :store store
        :task task
        :task-id (task-id task)
        :wave wave
        :budget budget
        :cancellation-token cancellation-token
        :deadline (task-deadline task)
        :resource-requirements (%scheduler-task-resource-requirements task)
        :required-capabilities (%scheduler-task-required-capabilities task)))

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
        (call-with-orchestration-fibers
         callables
         :cancellation-token cancellation-token
         :name "orchestration-task")
        (mapcar #'funcall callables))))

(defun %scheduler-begin-task (store task)
  "Move TASK into an execution state before invoking its callback.

RFC lifecycle tasks are advanced through :CREATED -> :QUEUED -> :ASSIGNED ->
:RUNNING."
  (labels ((advance (current status)
             (task-store-update store (task-id current)
                                :expected-revision (task-revision current)
                                :status status
                                :reason "scheduler-start")))
    (case (task-status task)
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
         (task-result-of
           (if (typep result 'task-result)
               result
               (make-task-result :task-id task-id :status :completed
                                 :content result))))
    (task-store-update store task-id
                       :expected-revision (task-revision current)
                       :status :completed
                       :result task-result-of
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
                           &key budget cancellation-token (update-tasks t) (wave 0)
                                (now nil now-supplied-p))
  "Execute at most SCHEDULER-MAX-CONCURRENT ready tasks and update task state.

FUNCTION is called as (funcall function task context). Context contains
:SCHEDULER, :STORE, :TASK, :TASK-ID, :WAVE, :BUDGET, :DEADLINE,
:RESOURCE-REQUIREMENTS, :REQUIRED-CAPABILITIES, and :CANCELLATION-TOKEN.
Returns a wave summary plist."
  (check-type scheduler orchestration-scheduler)
  (check-type store task-store)
  (unless (functionp function)
    (%scheduler-invalid (format nil "Scheduler task function must be a function, got ~S."
                                function)))
  (when (and budget (not (typep budget 'orchestration-budget)))
    (%scheduler-invalid (format nil "Scheduler budget must be NIL or ORCHESTRATION-BUDGET, got ~S."
                                budget)))
  (when (and cancellation-token (not (typep cancellation-token 'cancellation-token)))
    (%scheduler-invalid
     (format nil "Scheduler cancellation token must be NIL or CANCELLATION-TOKEN, got ~S."
             cancellation-token)))
  (when (and now-supplied-p now (not (realp now)))
    (%scheduler-invalid (format nil "Scheduler now must be a real, got ~S." now)))
  (let* ((current-now (if now-supplied-p now (platform-monotonic-seconds)))
         (cancelled-p (%scheduler-cancelled-token-p cancellation-token))
         (budget-expired-p (and budget (budget-expired-p budget :now current-now)))
         (all-ready (scheduler-plan scheduler store))
         (expired (remove-if-not (lambda (task)
                                   (let ((deadline (task-deadline task)))
                                     (and deadline (<= deadline current-now))))
                                 all-ready))
         (live-ready (remove-if (lambda (task)
                                  (member task expired :test #'eq))
                                all-ready))
         (ready (if (or cancelled-p budget-expired-p)
                    live-ready
                    (subseq live-ready 0
                            (min (scheduler-max-concurrent scheduler)
                                 (length live-ready)))))
         (results '()))
    (dolist (task expired)
      (when update-tasks
        (handler-case
            (%scheduler-fail-task store task "Task deadline expired." nil)
          (error () nil)))
      (push (list :task-id (task-id task)
                  :status :failed
                  :result nil
                  :condition-text "Task deadline expired.")
            results))
    (cond
      ((null ready)
       (list :wave wave :scheduled 0
             :results (nreverse results)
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

Returns a summary plist with :STATUS (:COMPLETED, :FAILED, :BLOCKED,
:CANCELLED, or :BUDGET-EXCEEDED), :WAVES, :RESULTS, and :REMAINING task ids."
  (check-type scheduler orchestration-scheduler)
  (check-type store task-store)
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
