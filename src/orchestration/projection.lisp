(in-package #:lisp-harness.orchestration)

;;; Durable orchestration projections

(defun project-jobs (target)
  "Project durable job extension events from TARGET into latest job records."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :job))
      (let* ((data (%copy-extension-data event))
             (id (getf data :job-id)))
        (unless (nth-value 1 (gethash id by-id))
          (setf order (append order (list id))))
        (let ((previous (or (gethash id by-id) '())))
          (setf (gethash id by-id)
                (append
                 (list :id id
                       :kind (or (getf data :kind) (getf previous :kind))
                       :status (or (getf data :status) (getf previous :status))
                       :error (or (getf data :error) (getf previous :error))
                       :result-summary
                       (or (getf data :result-summary)
                           (getf previous :result-summary)))
                 (when (getf data :action)
                   (list :action (getf data :action))))))))
    (loop for id in order
          collect (gethash id by-id))))

(defun project-subagents (target)
  "Project durable parent-visible subagent extension events from TARGET."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :subagent))
      (let* ((data (%copy-extension-data event))
             (name (getf data :name))
             (session-id (getf data :session-id))
             (key (or name session-id "subagent")))
        (unless (nth-value 1 (gethash key by-id))
          (setf order (append order (list key))))
        (let ((previous (or (gethash key by-id) '())))
          (setf (gethash key by-id)
                (append
                 (list :name (or name (getf previous :name))
                       :session-id (or session-id (getf previous :session-id))
                       :provider-id (or (getf data :provider-id)
                                        (getf previous :provider-id))
                       :depth (or (getf data :depth) (getf previous :depth))
                       :forked-p (or (getf data :forked-p)
                                     (getf previous :forked-p))
                       :status (or (getf data :status) (getf previous :status))
                       :task-preview (or (getf data :task-preview)
                                         (getf previous :task-preview))
                       :output-preview (or (getf data :output-preview)
                                           (getf previous :output-preview))
                       :action (getf data :action)))))))
    (loop for key in order
          collect (gethash key by-id))))

(defun %latest-skill-catalog-event (target)
  (let ((found nil))
    (dolist (event (%orchestration-log-events target) found)
      (when (and (typep event '<instruction-event>)
                 (equal "skill-catalog" (instruction-event-source event)))
        (setf found event)))))

(defun project-orchestration-state (target)
  "Return durable orchestration projections for TARGET."
  (let* ((skill-event (%latest-skill-catalog-event target))
         (skill-metadata (and skill-event (instruction-event-metadata skill-event))))
    (list :todos (project-todos target)
          :plan-mode (plan-mode-state target)
          :goal (session-goal target)
          :tasks (task-projection target)
          :jobs (project-jobs target)
          :workflow-runs (project-workflow-runs target)
          :workflow-version-runs (project-workflow-version-runs target)
          :handoffs (project-handoffs target)
          :supervisors (project-supervisors target)
          :subagents (project-subagents target)
          :skill-catalog (when skill-event
                           (list :sequence (session-event-sequence skill-event)
                                 :revision (getf skill-metadata :skill-catalog-revision)
                                 :digest (getf skill-metadata :skill-catalog-digest)
                                 :skill-ids (copy-list (getf skill-metadata :skill-ids)))))))
