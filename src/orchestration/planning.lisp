(in-package #:lisp-harness.orchestration)

;;; Todo list events and tool

(defparameter +todo-statuses+ '(:pending :in_progress :completed :cancelled))

(defun %planning-invalid (reason)
  (error 'invalid-planning-state :reason reason))

(defun make-todo-item (&key id content (status :pending))
  "Create a validated todo item plist."
  (unless (and (stringp content) (plusp (length content)))
    (%planning-invalid (format nil "Todo content must be a non-empty string, got ~S."
                               content)))
  (unless (or (null id) (and (stringp id) (plusp (length id))))
    (%planning-invalid (format nil "Todo id must be NIL or a non-empty string, got ~S."
                               id)))
  (unless (member status +todo-statuses+ :test #'eq)
    (%planning-invalid (format nil "Todo status must be one of ~S, got ~S."
                               +todo-statuses+ status)))
  (list :id id :content content :status status))

(defun %normalize-todo-items (items)
  (unless (and (%proper-list-p items) (every #'%plist-p items))
    (%planning-invalid (format nil "Todo items must be a list of plists, got ~S." items)))
  (let ((normalized '()))
    (loop for index from 1
          for item in items
          do (let ((id (getf item :id (format nil "todo-~D" index)))
                   (content (getf item :content))
                   (status (getf item :status :pending)))
               (push (make-todo-item :id id :content content :status status)
                     normalized)))
    (nreverse normalized)))

(defun write-todos (target items)
  "Append a durable todo-write event to TARGET and return the event."
  (let ((normalized (%normalize-todo-items items)))
    (%append-extension target :todo-write
                       (list :items normalized)
                       :source "planning"
                       :flush t)))

(defun project-todos (target)
  "Return the latest durable todo list from TARGET, or NIL."
  (let ((latest nil))
    (dolist (event (%extension-events target :kind :todo-write) latest)
      (setf latest (copy-tree (getf (%copy-extension-data event) :items))))))

(defun todo-tool-definition ()
  "Return the model-facing :TODO_WRITE tool definition."
  (make-tool-definition
   :id :todo_write
   :description "Replace the session todo list with validated items."
   :parameters
   (list (make-tool-parameter
          :name :items
          :type 'list
          :required-p t
          :description "List of todo plists with :content, optional :id and :status."))
   :side-effect-p nil))

(defun todo-tool-handler (target)
  "Return the :TODO_WRITE tool handler writing durable events to TARGET."
  (lambda (arguments execution-context)
    (declare (ignore execution-context))
    (let* ((items (getf arguments :items))
           (event (write-todos target items))
           (stored (project-todos target)))
      (declare (ignore event))
      (format nil "Wrote ~D todo item~:P." (length stored)))))

;;; Soft plan mode and exit-plan tool

(defun plan-mode-state (target)
  "Return the latest durable plan-mode state plist from TARGET, or NIL."
  (let ((latest nil))
    (dolist (event (%extension-events target :kind :plan-mode) latest)
      (setf latest (%copy-extension-data event)))))

(defun plan-mode-p (target)
  "Return true when the latest durable plan-mode event is enabled."
  (let ((state (plan-mode-state target)))
    (and state (not (null (getf state :enabled-p))))))

(defun enter-plan-mode (target &key (reason ""))
  "Append an enabled soft plan-mode event to TARGET and return it."
  (unless (stringp reason)
    (%planning-invalid (format nil "Plan mode reason must be a string, got ~S." reason)))
  (%append-extension target :plan-mode
                     (list :enabled-p t :reason reason)
                     :source "planning"
                     :flush t))

(defun exit-plan-mode (target &key (summary ""))
  "Append a disabled soft plan-mode event to TARGET and return it."
  (unless (stringp summary)
    (%planning-invalid (format nil "Plan summary must be a string, got ~S." summary)))
  (%append-extension target :plan-mode
                     (list :enabled-p nil :summary summary)
                     :source "planning"
                     :flush t))

(defun exit-plan-tool-definition ()
  "Return the model-facing :EXIT_PLAN tool definition."
  (make-tool-definition
   :id :exit_plan
   :description "Exit soft plan mode with an optional summary."
   :parameters
   (list (make-tool-parameter :name :summary :type 'string :default ""))
   :side-effect-p nil))

(defun exit-plan-tool-handler (target)
  "Return the :EXIT_PLAN handler updating durable state in TARGET."
  (lambda (arguments execution-context)
    (declare (ignore execution-context))
    (exit-plan-mode target :summary (or (getf arguments :summary) ""))
    "Plan mode exited."))

(defun planning-tool-definitions ()
  "Return todo and exit-plan model tool definitions."
  (list (todo-tool-definition) (exit-plan-tool-definition)))

(defun planning-tool-handlers (target)
  "Return a tool-handler plist for todo and exit-plan tools over TARGET."
  (list :todo_write (todo-tool-handler target)
        :exit_plan (exit-plan-tool-handler target)))

;;; Same-session goals and continuation

(defun %goal-from-data (data)
  (copy-tree (getf data :goal)))

(defun session-goal (target)
  "Return the latest durable goal plist for TARGET, or NIL."
  (let ((latest nil))
    (dolist (event (%extension-events target :kind :goal) latest)
      (setf latest (%goal-from-data (%copy-extension-data event))))))

(defun set-session-goal (target text &key (id "goal"))
  "Create/replace the active same-session goal and return its plist."
  (unless (and (stringp text) (plusp (length text)))
    (%planning-invalid (format nil "Goal text must be a non-empty string, got ~S." text)))
  (unless (and (stringp id) (plusp (length id)))
    (%planning-invalid (format nil "Goal id must be a non-empty string, got ~S." id)))
  (let ((goal (list :id id :text text :status :active :continuations 0
                    :last-reason nil :summary nil)))
    (%append-extension target :goal
                       (list :action :set :goal goal)
                       :source "planning"
                       :flush t)
    (copy-tree goal)))

(defun continue-session-goal (target &key (reason ""))
  "Increment the active goal's continuation count and return the updated goal."
  (unless (stringp reason)
    (%planning-invalid (format nil "Continuation reason must be a string, got ~S." reason)))
  (let ((goal (session-goal target)))
    (unless (and goal (eq :active (getf goal :status)))
      (%planning-invalid "No active goal is available to continue."))
    (let ((updated (copy-tree goal)))
      (setf (getf updated :continuations) (1+ (or (getf updated :continuations) 0))
            (getf updated :last-reason) reason)
      (%append-extension target :goal
                         (list :action :continued :goal updated)
                         :source "planning"
                         :flush t)
      (copy-tree updated))))

(defun complete-session-goal (target &key (summary ""))
  "Mark the latest goal :COMPLETED and return the updated goal."
  (unless (stringp summary)
    (%planning-invalid (format nil "Goal summary must be a string, got ~S." summary)))
  (let ((goal (session-goal target)))
    (unless goal
      (%planning-invalid "No goal exists to complete."))
    (let ((updated (copy-tree goal)))
      (setf (getf updated :status) :completed
            (getf updated :summary) summary)
      (%append-extension target :goal
                         (list :action :completed :goal updated)
                         :source "planning"
                         :flush t)
      (copy-tree updated))))

(defun cancel-session-goal (target &key (reason ""))
  "Mark the latest goal :CANCELLED and return the updated goal."
  (unless (stringp reason)
    (%planning-invalid (format nil "Goal cancellation reason must be a string, got ~S."
                               reason)))
  (let ((goal (session-goal target)))
    (unless goal
      (%planning-invalid "No goal exists to cancel."))
    (let ((updated (copy-tree goal)))
      (setf (getf updated :status) :cancelled
            (getf updated :last-reason) reason)
      (%append-extension target :goal
                         (list :action :cancelled :goal updated)
                         :source "planning"
                         :flush t)
      (copy-tree updated))))

(defun goal-continuation-message (goal)
  "Return a durable continuation prompt string for GOAL."
  (unless (and (%plist-p goal) (stringp (getf goal :text)))
    (%planning-invalid (format nil "Goal must be a plist with :TEXT, got ~S." goal)))
  (format nil "Continue working toward the active goal: ~A~@[ (~A)~]"
          (getf goal :text)
          (let ((reason (getf goal :last-reason)))
            (and (stringp reason) (plusp (length reason)) reason))))

;;; Background jobs and host schedules

(defparameter +job-statuses+ '(:registered :running :settled :cancelled))

(defclass <background-job> ()
  ((id :initarg :id :reader job-id)
   (kind :initarg :kind :initform :task :reader job-kind)
   (function :initarg :function :reader job-function)
   (status :initarg :status :initform :registered :accessor job-status)
   (result :initform nil :accessor job-result)
   (condition :initform nil :accessor job-condition)
   (output-ring :initform '() :accessor %job-output-ring)
   (output-limit :initarg :output-limit :initform 20 :reader job-output-limit)
   (metadata :initarg :metadata :initform nil :reader %job-metadata))
  (:documentation "Background job registration with lifecycle status and bounded output ring."))

(defun job-output-ring (job)
  "Return JOB's bounded output ring in chronological order as a fresh list."
  (check-type job <background-job>)
  (copy-list (%job-output-ring job)))

(defun job-metadata (job)
  "Return a fresh copy of JOB's metadata."
  (check-type job <background-job>)
  (copy-list (%job-metadata job)))

(defun job-failed-p (job)
  "Return true when JOB settled with an error condition."
  (check-type job <background-job>)
  (not (null (job-condition job))))

(defun job-emit-output (job text)
  "Append TEXT to JOB's bounded output ring and return TEXT."
  (check-type job <background-job>)
  (unless (stringp text)
    (error 'invalid-job :reason (format nil "Job output must be a string, got ~S." text)))
  (let ((ring (append (%job-output-ring job) (list (copy-seq text))))
        (limit (job-output-limit job)))
    (when (> (length ring) limit)
      (setf ring (last ring limit)))
    (setf (%job-output-ring job) ring))
  text)

(defclass <job-schedule> ()
  ((job-id :initarg :job-id :reader job-schedule-job-id)
   (due-at :initarg :due-at :reader job-schedule-due-at)
   (interval :initarg :interval :initform nil :reader job-schedule-interval)
   (fired-p :initform nil :accessor %job-schedule-fired-p))
  (:documentation "Host schedule entry for a registered background job."))

(defclass <job-manager> ()
  ((target :initarg :target :reader job-manager-target)
   (jobs :initform (make-hash-table :test #'equal) :reader %job-manager-jobs)
   (order :initform '() :accessor %job-manager-order)
   (schedules :initform '() :accessor %job-manager-schedules))
  (:documentation "Durable background job host with registered/settled lifecycle events."))

(defun make-job-manager (&key log handle)
  "Create a <JOB-MANAGER> over exactly one of :LOG or :HANDLE."
  (unless (or (and log (not handle)) (and handle (not log)))
    (error 'invalid-job :reason "Specify exactly one of :LOG or :HANDLE."))
  (let ((target (or log handle)))
    (unless (or (typep target '<session-log>) (typep target '<session-handle>))
      (error 'invalid-job
             :reason (format nil "Job manager target must be a log or handle, got ~S."
                             target)))
    (make-instance '<job-manager> :target target)))

(defun %job-append (manager action job &key error-text result-summary)
  (%append-extension
   (job-manager-target manager)
   :job
   (list :action action
         :job-id (job-id job)
         :kind (job-kind job)
         :status (job-status job)
         :error error-text
         :result-summary result-summary)
   :source "job-manager"
   :flush t))

(defun job-manager-register (manager id function &key (kind :task)
                                                        (output-limit 20) metadata)
  "Register background job ID and durably append a :REGISTERED event."
  (check-type manager <job-manager>)
  (unless (and (stringp id) (plusp (length id)))
    (error 'invalid-job :reason (format nil "Job id must be a non-empty string, got ~S." id)))
  (when (nth-value 1 (gethash id (%job-manager-jobs manager)))
    (error 'duplicate-job :job-id id))
  (unless (or (functionp function) (and (symbolp function) (fboundp function)))
    (error 'invalid-job :reason (format nil "Job function must be callable, got ~S."
                                        function)))
  (unless (and kind (symbolp kind))
    (error 'invalid-job :reason (format nil "Job kind must be a non-nil symbol, got ~S."
                                        kind)))
  (unless (and (integerp output-limit) (plusp output-limit))
    (error 'invalid-job :reason (format nil "Job output limit must be a positive integer, got ~S."
                                        output-limit)))
  (%validate-metadata metadata (lambda (reason) (error 'invalid-job :reason reason)))
  (let ((job (make-instance '<background-job>
                            :id id
                            :kind kind
                            :function function
                            :status :registered
                            :output-limit output-limit
                            :metadata (copy-list metadata))))
    (setf (gethash id (%job-manager-jobs manager)) job
          (%job-manager-order manager)
          (append (%job-manager-order manager) (list id)))
    (%job-append manager :registered job)
    job))

(defun job-manager-find (manager id)
  "Return the <BACKGROUND-JOB> named ID, or NIL."
  (check-type manager <job-manager>)
  (gethash id (%job-manager-jobs manager)))

(defun job-manager-jobs (manager)
  "Return all jobs in registration order."
  (check-type manager <job-manager>)
  (mapcar (lambda (id) (gethash id (%job-manager-jobs manager)))
          (%job-manager-order manager)))

(defun job-manager-run-job (manager id)
  "Run registered job ID synchronously and return its settled <BACKGROUND-JOB>."
  (check-type manager <job-manager>)
  (let ((job (or (job-manager-find manager id)
                 (error 'unknown-job :job-id id))))
    (unless (eq (job-status job) :registered)
      (error 'invalid-job
             :reason (format nil "Job ~S is not in :REGISTERED status (status ~S)."
                             id (job-status job))))
    (setf (job-status job) :running)
    (%job-append manager :started job)
    (handler-case
        (let ((result (funcall (job-function job) job)))
          (setf (job-result job) result
                (job-condition job) nil
                (job-status job) :settled)
          (%job-append manager :settled job
                       :result-summary (format nil "~A" result))
          job)
      (error (condition)
        (setf (job-condition job) condition
              (job-status job) :settled)
        (%job-append manager :settled job
                     :error-text (format nil "~A" condition))
        job))))

(defun job-manager-schedule (manager job-id &key (due-at 0) interval)
  "Schedule registered JOB-ID at DUE-AT (number) with optional positive INTERVAL."
  (check-type manager <job-manager>)
  (let ((job (or (job-manager-find manager job-id)
                 (error 'unknown-job :job-id job-id))))
    (unless (eq (job-status job) :registered)
      (error 'invalid-job
             :reason (format nil "Only :REGISTERED jobs can be scheduled, got ~S."
                             (job-status job))))
    (unless (realp due-at)
      (error 'invalid-job :reason (format nil "Schedule due-at must be a real number, got ~S."
                                          due-at)))
    (unless (or (null interval) (and (realp interval) (plusp interval)))
      (error 'invalid-job :reason (format nil "Schedule interval must be NIL or a positive real, got ~S."
                                          interval)))
    (let ((schedule (make-instance '<job-schedule>
                                   :job-id job-id :due-at due-at :interval interval)))
      (setf (%job-manager-schedules manager)
            (append (%job-manager-schedules manager) (list schedule)))
      schedule)))

(defun job-manager-schedules (manager)
  "Return the manager's schedules in registration order."
  (check-type manager <job-manager>)
  (copy-list (%job-manager-schedules manager)))

(defun job-manager-run-due-jobs (manager &key (now 0))
  "Run registered jobs whose schedules are due at NOW; return run jobs in order.

One-shot schedules fire once. Recurring schedules with an INTERVAL requeue the
job after each run and leave it :REGISTERED for the next occurrence."
  (check-type manager <job-manager>)
  (unless (realp now)
    (error 'invalid-job :reason (format nil "Schedule clock now must be real, got ~S." now)))
  (let ((ran '()))
    (dolist (schedule (sort (copy-list (%job-manager-schedules manager))
                            #'< :key #'job-schedule-due-at))
      (when (and (not (%job-schedule-fired-p schedule))
                 (<= (job-schedule-due-at schedule) now))
        (let ((job (job-manager-find manager (job-schedule-job-id schedule))))
          (when (and job (eq (job-status job) :registered))
            (setf (%job-schedule-fired-p schedule) t)
            (let ((run-job (job-manager-run-job manager (job-schedule-job-id schedule))))
              (push run-job ran)
              (when (job-schedule-interval schedule)
                (let ((next-due (+ (job-schedule-due-at schedule)
                                   (job-schedule-interval schedule))))
                  (setf (job-status job) :registered)
                  (setf (%job-manager-schedules manager)
                        (append (%job-manager-schedules manager)
                                (list (make-instance '<job-schedule>
                                                     :job-id (job-schedule-job-id schedule)
                                                     :due-at next-due
                                                     :interval
                                                     (job-schedule-interval schedule))))))))))))
    (nreverse ran)))

;;; Background job model tools

(defun job-tool-definitions ()
  "Return model tool definitions for listing, inspecting, and running jobs."
  (list
   (make-tool-definition
    :id :job_list
    :description "List registered and settled background jobs."
    :parameters nil
    :side-effect-p nil)
   (make-tool-definition
    :id :job_status
    :description "Show background job status, output ring, and result/error."
    :parameters (list (make-tool-parameter :name :id :type 'string :required-p t))
    :side-effect-p nil)
   (make-tool-definition
    :id :job_run
    :description "Run a registered background job to settlement."
    :parameters (list (make-tool-parameter :name :id :type 'string :required-p t))
    :side-effect-p t)))

(defun %render-job-summary (job)
  (format nil "~A [~A] kind=~A outputs=~D~@[ error=~A~]"
          (job-id job)
          (job-status job)
          (job-kind job)
          (length (job-output-ring job))
          (and (job-condition job)
               (format nil "~A" (job-condition job)))))

(defun job-tool-handlers (manager)
  "Return a tool-handler plist for job list/status/run tools."
  (check-type manager <job-manager>)
  (list
   :job_list
   (lambda (arguments execution-context)
     (declare (ignore arguments execution-context))
     (let ((jobs (job-manager-jobs manager)))
       (if (null jobs)
           "(no jobs)"
           (with-output-to-string (stream)
             (dolist (job jobs)
               (write-string (%render-job-summary job) stream)
               (terpri stream))))))
   :job_status
   (lambda (arguments execution-context)
     (declare (ignore execution-context))
     (let ((job (or (job-manager-find manager (getf arguments :id))
                    (error 'unknown-job :job-id (getf arguments :id)))))
       (with-output-to-string (stream)
         (format stream "status=~S~%output=~S~%result=~S~%"
                 (job-status job)
                 (job-output-ring job)
                 (job-result job))
         (when (job-condition job)
           (format stream "error=~A~%" (job-condition job))))))
   :job_run
   (lambda (arguments execution-context)
     (declare (ignore execution-context))
     (%render-job-summary
      (job-manager-run-job manager (getf arguments :id))))))
