(in-package #:ailh-product-adapter)

;;; Task, job, and product tool wrappers

(defparameter +product-task-statuses+
  '(:created :queued :assigned :running :waiting :paused
    :completed :failed :cancelled :blocked
    :pending :in-progress))

(defun %parse-task-status-string (value)
  (when value
    (let* ((normalized (substitute #\- #\_ (string-upcase value)))
           (keyword (intern normalized :keyword)))
      (unless (member keyword +product-task-statuses+ :test #'eq)
        (error 'invalid-task :reason (format nil "Unknown task status string ~S." value)))
      keyword)))

(defun task-tool-definitions ()
  "Return model tool definitions for creating, updating, and querying tasks."
  (list
   (make-tool-definition
    :id :task_create
    :description "Create task."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :title :type 'string :required-p t)
          (make-tool-parameter :name :description :type 'string :default "")
          (make-tool-parameter :name :blocked_by :type 'list :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :write_scopes :type 'list :default nil)
          (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :input :type t :default nil)
          (make-tool-parameter :name :assigned_agent_id :type t :default nil)
          (make-tool-parameter :name :parent_task_id :type '(or null string) :default nil)
          (make-tool-parameter :name :budget :type t :default nil)
          (make-tool-parameter :name :deadline :type '(or null real) :default nil)))
   (make-tool-definition
    :id :task_update
    :description "Update task lifecycle or fields."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :expected_revision :type 'integer :required-p t)
          (make-tool-parameter :name :title :type '(or null string) :default nil)
          (make-tool-parameter :name :description :type '(or null string) :default nil)
          (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :blocked_by :type 'list :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :write_scopes :type 'list :default nil)
          (make-tool-parameter :name :input :type t :default nil)
          (make-tool-parameter :name :assigned_agent_id :type t :default nil)
          (make-tool-parameter :name :parent_task_id :type '(or null string) :default nil)
          (make-tool-parameter :name :result :type t :default nil)
          (make-tool-parameter :name :error :type t :default nil)
          (make-tool-parameter :name :budget :type t :default nil)
          (make-tool-parameter :name :deadline :type '(or null real) :default nil)
          (make-tool-parameter :name :reason :type '(or null string) :default nil)))
   (make-tool-definition
    :id :task_query
    :description "Query tasks."
    :parameters
    (list (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :ready_only :type 'boolean :default nil)))))

(defun %render-task-line (record)
  (format nil "~A [~A] rev=~D owner=~A~@[ assigned=~A~] blockedBy=~{~A~^,~} scopes=~{~A~^,~}~@[ result=~A~] title=~A"
          (task-id record)
          (task-status record)
          (task-revision record)
          (or (task-owner record) "-")
          (task-assigned-agent-id record)
          (task-blocked-by record)
          (task-write-scopes record)
          (let ((result (task-result-of record)))
            (and result (task-result-status result)))
          (task-title record)))

(defun task-tool-handlers (store)
  "Return a tool-handler plist for task create/update/query over STORE."
  (check-type store task-store)
  (labels ((present-p (arguments key)
             (loop for (candidate nil) on arguments by #'cddr
                   thereis (eq candidate key))))
    (list
     :task_create
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let ((record
               (task-store-create
                store
                :id (getf arguments :id)
                :title (getf arguments :title)
                :description (or (getf arguments :description) "")
                :status (or (%parse-task-status-string (getf arguments :status nil))
                            :pending)
                :blocked-by (getf arguments :blocked_by nil)
                :owner (getf arguments :owner nil)
                :write-scopes (getf arguments :write_scopes nil)
                :input (getf arguments :input nil)
                :assigned-agent-id (getf arguments :assigned_agent_id nil)
                :parent-task-id (getf arguments :parent_task_id nil)
                :budget (getf arguments :budget nil)
                :deadline (getf arguments :deadline nil))))
         (%render-task-line record)))
     :task_update
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let ((update-args
               (list :expected-revision (getf arguments :expected_revision))))
         (when (getf arguments :title nil)
           (setf update-args (append update-args (list :title (getf arguments :title)))))
         (when (getf arguments :description nil)
           (setf update-args (append update-args
                                     (list :description (getf arguments :description)))))
         (when (getf arguments :status nil)
           (setf update-args (append update-args
                                     (list :status
                                           (%parse-task-status-string
                                            (getf arguments :status))))))
         (when (getf arguments :blocked_by nil)
           (setf update-args (append update-args
                                     (list :blocked-by (getf arguments :blocked_by)))))
         (when (getf arguments :owner nil)
           (setf update-args (append update-args
                                     (list :owner (getf arguments :owner)))))
         (when (getf arguments :write_scopes nil)
           (setf update-args (append update-args
                                     (list :write-scopes
                                           (getf arguments :write_scopes)))))
         (dolist (mapping '((:input . :input)
                            (:assigned_agent_id . :assigned-agent-id)
                            (:parent_task_id . :parent-task-id)
                            (:result . :result)
                            (:error . :error)
                            (:budget . :budget)
                            (:deadline . :deadline)
                            (:reason . :reason)))
           (let ((source (car mapping))
                 (target (cdr mapping)))
             (when (present-p arguments source)
               (setf update-args
                     (append update-args (list target (getf arguments source)))))))
         (%render-task-line
          (apply #'task-store-update store (getf arguments :id) update-args))))
     :task_query
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let ((records
               (task-store-query
                store
                :status (%parse-task-status-string (getf arguments :status nil))
                :owner (getf arguments :owner nil)
                :ready-only (getf arguments :ready_only nil))))
         (if (null records)
             "(no tasks)"
             (with-output-to-string (stream)
               (dolist (record records)
                 (write-string (%render-task-line record) stream)
                 (terpri stream)))))))))

(defun make-task-tool-executor (store)
  "Create a TOOL-EXECUTOR with the model task tools bound to STORE."
  (make-tool-executor :handlers (task-tool-handlers store)))

;;; Background job model tools

(defun job-tool-definitions ()
  "Return model tool definitions for listing, inspecting, and running jobs."
  (list
   (make-tool-definition
    :id :job_list
    :description "List jobs."
    :parameters nil
    :side-effect-p nil)
   (make-tool-definition
    :id :job_status
    :description "Job status."
    :parameters (list (make-tool-parameter :name :id :type 'string :required-p t))
    :side-effect-p nil)
   (make-tool-definition
    :id :job_run
    :description "Run job."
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
  (check-type manager job-manager)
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

;;; Job product tools

(defun %product-job-tool-definitions ()
  (append
   (job-tool-definitions)
   (list
    (make-tool-definition
     :id :job_run_due
     :description "Run due jobs."
     :parameters (list (make-tool-parameter :name :now :type 'real :default 0))
     :side-effect-p t))))

(defun %product-job-handlers (orchestration-runtime)
  (flet ((manager (execution-context)
           (let* ((target (%execution-target execution-context))
                  (state (orchestration-session-state-for orchestration-runtime target)))
             (orchestration-session-job-manager state))))
    (list
     :job_list (lambda (arguments execution-context)
                 (funcall (getf (job-tool-handlers (manager execution-context)) :job_list)
                          arguments execution-context))
     :job_status (lambda (arguments execution-context)
                   (funcall (getf (job-tool-handlers (manager execution-context)) :job_status)
                            arguments execution-context))
     :job_run (lambda (arguments execution-context)
                (funcall (getf (job-tool-handlers (manager execution-context)) :job_run)
                         arguments execution-context))
     :job_run_due
     (lambda (arguments execution-context)
       (let ((ran (job-manager-run-due-jobs (manager execution-context)
                                            :now (or (getf arguments :now) 0))))
         (if (null ran)
             "(no due jobs)"
             (with-output-to-string (stream)
               (dolist (job ran)
                 (write-string (%render-job-summary job) stream)
                 (terpri stream)))))))))

;;; Task tool wrappers

(defun %product-task-handlers (orchestration-runtime)
  (flet ((handlers (execution-context)
           (let* ((target (%execution-target execution-context))
                  (state (orchestration-session-state-for orchestration-runtime target)))
             (task-tool-handlers (orchestration-session-task-store state)))))
    (list
     :task_create (lambda (arguments execution-context)
                    (funcall (getf (handlers execution-context) :task_create)
                             arguments execution-context))
     :task_update (lambda (arguments execution-context)
                    (funcall (getf (handlers execution-context) :task_update)
                             arguments execution-context))
     :task_query (lambda (arguments execution-context)
                   (funcall (getf (handlers execution-context) :task_query)
                            arguments execution-context)))))

