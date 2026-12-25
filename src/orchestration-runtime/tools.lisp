(in-package #:ailh-orchestration-runtime)

;;; Combined registration

(defmethod orchestration-tool-definitions ()
  "Return all model-facing orchestration tool definitions."
  (append
   (list (skill-loader-tool-definition))
   (product-planning-tool-definitions)
   (task-tool-definitions)
   (%product-job-tool-definitions)
   (product-subagent-tool-definitions)
   (product-workflow-tool-definitions)))

(defmethod orchestration-tool-ids ()
  "Return all orchestration tool ids in definition order."
  (mapcar #'ailh-ir:tool-definition-id
          (orchestration-tool-definitions)))

(defparameter +orchestration-read-tool-ids+
  '(:skill :goal_get :task_query :job_list :job_status :subagent_list
    :subagent_status :workflow_list :workflow_status))

(defmethod orchestration-tool-id-p ((tool-id symbol))
  "Return true when TOOL-ID is an orchestration product tool id."
  (member tool-id (orchestration-tool-ids) :test #'eq))

(defun %product-skill-handler (catalog)
  (check-type catalog skill-catalog)
  (lambda (arguments execution-context)
    (let* ((context (and execution-context
                         (tool-execution-context-context execution-context)))
           (registry (and context
                          (handler-case (context-skill-registry context)
                            (skill-registry-missing () nil))))
           (raw (getf arguments :id)))
      (unless (stringp raw)
        (error 'invalid-skill-selection
               :reason (format nil "Skill loader id must be a string, got ~S." raw)))
      (let ((skill
              (or (and registry
                       (find raw (skill-registry-skills registry)
                             :key (lambda (candidate)
                                    (symbol-name (skill-id candidate)))
                             :test #'string-equal))
                  (find raw (skill-catalog-skills catalog)
                        :key (lambda (candidate)
                               (symbol-name (skill-id candidate)))
                        :test #'string-equal))))
        (unless skill
          (error 'unknown-skill :skill-id raw))
        (format nil "Skill: ~A~%~A"
                (skill-name skill)
                (skill-instructions skill))))))

(defun %product-handlers (orchestration-runtime)
  (append (list :skill (%product-skill-handler
                        (orchestration-runtime-skill-catalog orchestration-runtime)))
          (%product-planning-handlers orchestration-runtime)
          (%product-task-handlers orchestration-runtime)
          (%product-job-handlers orchestration-runtime)
          (%product-subagent-handlers orchestration-runtime)
          (%product-workflow-handlers orchestration-runtime)))

(defmethod orchestration-register-tools (orchestration-runtime registry executor)
  "Register orchestration tool definitions, handlers, and permissions."
  (check-type orchestration-runtime orchestration-runtime)
  (check-type registry tool-registry)
  (check-type executor tool-executor)
  (let ((handlers (%product-handlers orchestration-runtime)))
    (dolist (definition (orchestration-tool-definitions) registry)
      (let* ((tool-id (ailh-ir:tool-definition-id definition))
             (handler (getf handlers tool-id)))
        (unless handler
          (error 'invalid-orchestration-target
                 :reason (format nil "Missing handler for orchestration tool ~S." tool-id)))
        (tool-registry-register registry definition)
        (tool-executor-register executor tool-id handler)
        (tool-executor-register-permission
         executor
         (make-tool-permission
          :tool-id tool-id
          :risk-level (if (member tool-id +orchestration-read-tool-ids+ :test #'eq)
                          :low
                          :medium)
          :requires-approval-p nil))))))

;;; Exported subagent action helpers

(defun %orchestration-require-manager (orchestration-runtime)
  (or (orchestration-runtime-subagent-manager orchestration-runtime)
      (error 'invalid-subagent-execution
             :reason "Orchestration runtime has no subagent manager.")))

(defmethod orchestration-cancel-subagent (orchestration-runtime identifier &optional reason)
  "Cancel managed subagent IDENTIFIER and return its handle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-cancel handle (or reason "Subagent cancelled."))
    handle))

(defmethod orchestration-interrupt-subagent (orchestration-runtime identifier &optional reason)
  "Interrupt managed subagent IDENTIFIER and return its handle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-interrupt handle (or reason "Subagent interrupted."))
    handle))

(defun orchestration-wait-subagent (orchestration-runtime identifier
                                    &key (timeout 30.0))
  "Wait up to TIMEOUT seconds for managed subagent IDENTIFIER to settle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier))
         (deadline (make-platform-deadline timeout)))
    (loop
      (when (eq (managed-subagent-status handle) :settled)
        (return handle))
      (when (deadline-expired-p deadline)
        (return handle))
      (platform-sleep 0.02))))

(defun orchestration-send-subagent-message (orchestration-runtime identifier message
                                            &key (delivery :steer))
  "Send MESSAGE to managed subagent IDENTIFIER and return the message object."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-send-message handle message :delivery delivery)))

(defmethod orchestration-skill-text (orchestration-runtime identifier)
  "Return full lazy-loaded instructions for skill IDENTIFIER or signal UNKNOWN-SKILL."
  (check-type orchestration-runtime orchestration-runtime)
  (let* ((catalog (orchestration-runtime-skill-catalog orchestration-runtime))
         (name (%product-symbol-name identifier))
         (skill (and catalog
                     (find name (skill-catalog-skills catalog)
                           :key (lambda (candidate)
                                  (symbol-name (skill-id candidate)))
                           :test #'string-equal))))
    (unless skill
      (error 'unknown-skill :skill-id identifier))
    (format nil "Skill: ~A~%~A" (skill-name skill) (skill-instructions skill))))

(defmethod orchestration-register-workflow (orchestration-runtime workflow)
  "Register or replace WORKFLOW in ORCHESTRATION-RUNTIME's workflow registry."
  (check-type orchestration-runtime orchestration-runtime)
  (let ((registry (orchestration-runtime-workflow-registry orchestration-runtime)))
    (unless registry
      (error 'invalid-workflow-execution
             :reason "Orchestration runtime has no workflow registry."))
    (ailh-kernel:with-cleanup-errors-ignored
       (workflow-registry-remove registry (workflow-id workflow)))
    (workflow-registry-register registry workflow)))
