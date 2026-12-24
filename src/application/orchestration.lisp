(in-package #:ailh-application)

;;; Orchestration planning, todo, goal, and job adapters

(defun application-plan-mode-state (log)
  (plan-mode-state log))

(defun application-enter-plan-mode (log &key reason)
  (enter-plan-mode log :reason reason))

(defun application-exit-plan-mode (log &key summary)
  (exit-plan-mode log :summary summary))

(defun application-make-todo-item (content &key (status :pending))
  (make-todo-item :content content :status status))

(defun application-project-todos (log)
  (project-todos log))

(defun application-write-todos (log todos)
  (write-todos log todos))

(defun application-session-goal (log)
  (session-goal log))

(defun application-set-session-goal (log text)
  (set-session-goal log text))

(defun application-complete-session-goal (log &key summary)
  (complete-session-goal log :summary summary))

(defun application-continue-session-goal (log &key reason)
  (continue-session-goal log :reason reason))

(defun application-cancel-session-goal (log &key reason)
  (cancel-session-goal log :reason reason))

(defun application-run-orchestration-job (orchestration log job-id)
  (let* ((state-object (orchestration-session-state-for orchestration log))
         (manager (and state-object
                       (orchestration-session-job-manager state-object)))
         (job (and manager (job-manager-find manager job-id))))
    (when job
      (job-manager-run-job manager job-id)
      (values job (job-status job)))))
