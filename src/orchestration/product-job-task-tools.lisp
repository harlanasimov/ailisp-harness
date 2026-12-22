(in-package #:lisp-harness.orchestration)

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
                  (state (orchestration-session-state orchestration-runtime target)))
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
                  (state (orchestration-session-state orchestration-runtime target)))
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

