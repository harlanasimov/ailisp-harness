(in-package #:ailh-services)

;;; Application service orchestration/planning/goal/job/skill helpers

;;; Orchestration slash-command service helpers

(defun application-service-plan-mode (service agent-id)
  "Return the current plan mode state for SERVICE."
  (plan-mode-state (application-service-agent-event-log service agent-id)))

(defun application-service-enter-plan-mode (service agent-id &key (reason nil))
  "Enter plan mode for SERVICE."
  (enter-plan-mode (application-service-agent-event-log service agent-id)
                   :reason (or reason "Plan mode enabled.")))

(defun application-service-exit-plan-mode (service agent-id &key (summary nil))
  "Exit plan mode for SERVICE."
  (exit-plan-mode (application-service-agent-event-log service agent-id)
                  :summary (or summary "Plan mode disabled.")))

(defun application-service-make-todo-item (content &key (status :pending))
  "Create a normalized todo item for SERVICE."
  (make-todo-item :content content :status status))

(defun application-service-todos (service agent-id)
  "Return todos tracked by SERVICE."
  (project-todos (application-service-agent-event-log service agent-id)))

(defun application-service-write-todos (service agent-id todos)
  "Replace todos tracked by SERVICE."
  (write-todos (application-service-agent-event-log service agent-id) todos))

(defun application-service-session-goal (service agent-id)
  "Return the active goal for the session associated with SERVICE."
  (session-goal (application-service-agent-event-log service agent-id)))

(defun application-service-set-session-goal (service agent-id text)
  "Set the active session goal through SERVICE."
  (set-session-goal (application-service-agent-event-log service agent-id) text))

(defun application-service-complete-session-goal (service agent-id &key (summary nil))
  "Mark the active session goal complete through SERVICE."
  (complete-session-goal (application-service-agent-event-log service agent-id)
                         :summary (or summary "Goal completed.")))

(defun application-service-continue-session-goal (service agent-id &key (reason nil))
  "Continue the active session goal through SERVICE."
  (continue-session-goal (application-service-agent-event-log service agent-id)
                         :reason (or reason "Goal continued.")))

(defun application-service-cancel-session-goal (service agent-id &key (reason nil))
  "Cancel the active goal for the session associated with SERVICE."
  (cancel-session-goal (application-service-agent-event-log service agent-id)
                       :reason (or reason "Goal cancelled.")))

(defun application-service-run-orchestration-job (service agent-id job-id)
  "Run an orchestration job through SERVICE."
  (let* ((runtime (application-service-runtime service))
         (orchestration (and runtime (runtime-orchestration runtime)))
         (log (application-service-agent-event-log service agent-id))
         (state-object (and orchestration
                            (orchestration-session-state-for orchestration log)))
         (manager (and state-object
                       (orchestration-session-job-manager state-object)))
         (job (and manager (job-manager-find manager job-id))))
    (when job
      (job-manager-run-job manager job-id)
      (values job (job-status job)))))

(defun application-service-skill-text (service skill-id)
  "Return the text of skill SKILL-ID through SERVICE."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-skill-text runtime skill-id))))
