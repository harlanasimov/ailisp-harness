(in-package #:lisp-harness.orchestration)

;;; Additional planning/goal tools

(defun product-goal-tool-definitions ()
  "Return model-facing session goal tools."
  (list
   (make-tool-definition
    :id :goal_get
    :description "Session goal."
    :parameters nil)
   (make-tool-definition
    :id :goal_set
    :description "Set goal."
    :parameters (list (make-tool-parameter :name :text :type 'string :required-p t)
                      (make-tool-parameter :name :id :type 'string :default "goal")))
   (make-tool-definition
    :id :goal_continue
    :description "Continue goal."
    :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))
   (make-tool-definition
    :id :goal_complete
    :description "Complete goal."
    :parameters (list (make-tool-parameter :name :summary :type 'string :default "")))
   (make-tool-definition
    :id :goal_cancel
    :description "Cancel goal."
    :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))))

(defun %render-goal (goal)
  (if (null goal)
      "(no goal)"
      (format nil "goal ~A [~A] continuations=~D text=~A~@[ summary=~A~]~@[ reason=~A~]"
              (getf goal :id) (getf goal :status)
              (or (getf goal :continuations) 0)
              (getf goal :text)
              (getf goal :summary)
              (getf goal :last-reason))))

(defun %call-with-target (execution-context function)
  (funcall function (%execution-target execution-context)))

(defun product-planning-tool-definitions ()
  "Return M23 model-facing planning tools (todo/plan/goal)."
  (append
   (list
    (todo-tool-definition)
    (make-tool-definition
     :id :plan_enter
     :description "Enter plan mode."
     :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))
    (make-tool-definition
     :id :exit_plan_mode
     :description "Exit plan mode."
     :parameters (list (make-tool-parameter :name :summary :type 'string :default ""))))
   (product-goal-tool-definitions)))

(defun %product-planning-handlers (orchestration-runtime)
  (declare (ignore orchestration-runtime))
  (list
   :todo_write (lambda (arguments execution-context)
                 (%call-with-target
                  execution-context
                  (lambda (target)
                    (funcall (todo-tool-handler target) arguments execution-context))))
   :plan_enter (lambda (arguments execution-context)
                 (%call-with-target
                  execution-context
                  (lambda (target)
                    (enter-plan-mode target :reason (or (getf arguments :reason) ""))
                    "Plan mode entered.")))
   :exit_plan_mode (lambda (arguments execution-context)
                     (%call-with-target
                      execution-context
                      (lambda (target)
                        (exit-plan-mode target :summary (or (getf arguments :summary) ""))
                        "Plan mode exited.")))
   :goal_get (lambda (arguments execution-context)
               (declare (ignore arguments))
               (%call-with-target execution-context
                                  (lambda (target)
                                    (%render-goal (session-goal target)))))
   :goal_set (lambda (arguments execution-context)
               (%call-with-target
                execution-context
                (lambda (target)
                  (%render-goal
                   (set-session-goal target (getf arguments :text)
                                     :id (or (getf arguments :id) "goal"))))))
   :goal_continue (lambda (arguments execution-context)
                    (%call-with-target
                     execution-context
                     (lambda (target)
                       (%render-goal
                        (continue-session-goal target
                                               :reason (or (getf arguments :reason) ""))))))
   :goal_complete (lambda (arguments execution-context)
                    (%call-with-target
                     execution-context
                     (lambda (target)
                       (%render-goal
                        (complete-session-goal target
                                               :summary (or (getf arguments :summary) ""))))))
   :goal_cancel (lambda (arguments execution-context)
                  (%call-with-target
                   execution-context
                   (lambda (target)
                     (%render-goal
                      (cancel-session-goal target
                                           :reason (or (getf arguments :reason) ""))))))))

;;; Subagent and workflow model tools

(defun orchestration-worker-spec (orchestration-runtime execution-context
                                 &key system-prompt (max-turns 4)
                                      (max-tool-calls 8) timeout)
  "Build a bounded <SUBAGENT> specification using the current agent's model."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let* ((agent (%execution-agent execution-context))
         (registry (orchestration-runtime-tool-registry orchestration-runtime))
         (executor (orchestration-runtime-tool-executor orchestration-runtime)))
    (unless agent
      (error 'invalid-subagent-execution
             :reason "Subagent tools require an active parent agent."))
    (unless (and registry executor)
      (error 'invalid-subagent-execution
             :reason "Orchestration runtime has no tool registry/executor."))
    (make-subagent
     :id :orchestration-subagent
     :provider-id (agent-provider-id agent)
     :model (agent-model agent)
     :system-prompt system-prompt
     :tool-registry registry
     :tool-executor executor
     :max-turns max-turns
     :max-tool-calls max-tool-calls
     :timeout timeout)))

(defun %subagent-handle-status-text (handle)
  (format nil "~A [~A] session=~A provider=~A depth=~D~@[ forked-from=~A~]"
          (managed-subagent-name handle)
          (managed-subagent-status handle)
          (managed-subagent-session-id handle)
          (managed-subagent-provider-id handle)
          (managed-subagent-depth handle)
          (managed-subagent-forked-from handle)))

(defun %subagent-output-preview (result)
  (when result
    (let ((output (subagent-run-result-output result)))
      (when (stringp output)
        (if (> (length output) 400)
            (subseq output 0 400)
            output)))))

(defun %subagent-result-data (handle)
  (let ((result (managed-subagent-result handle)))
    (when result
      (list :status (subagent-run-result-status result)
            :turns (subagent-run-result-turns result)
            :tool-calls (subagent-run-result-tool-call-count result)
            :budget-exceeded-p (subagent-run-result-budget-exceeded-p result)
            :output-preview (%subagent-output-preview result)
            :condition-text (%product-render-condition
                             (subagent-run-result-condition result))))))

(defun %find-managed-subagent (manager identifier)
  (or (subagent-manager-find manager identifier)
      (error 'unknown-managed-subagent :identifier identifier)))

(defun %parent-subagent-handle (manager agent)
  (and agent
       (find-if (lambda (handle)
                  (eq (managed-subagent-agent handle) agent))
                (subagent-manager-list manager))))

(defun %append-parent-subagent-event (execution-context action data)
  (let ((target (%execution-target execution-context)))
    (%append-extension target :subagent
                       (append (list :action action) data)
                       :source "subagent-tools" :flush t)))

(defun %subagent-common-args (arguments)
  (let ((name (getf arguments :name))
        (task (getf arguments :task)))
    (values name task
            (getf arguments :system_prompt)
            (or (getf arguments :max_turns) 4)
            (or (getf arguments :max_tool_calls) 8)
            (getf arguments :timeout))))

(defun %spawn-subagent-handler (orchestration-runtime execution-context arguments
                                &key fork-from)
  (let ((manager (orchestration-runtime-subagent-manager orchestration-runtime))
        (execution-context execution-context))
    (unless manager
      (error 'invalid-subagent-execution
             :reason "Orchestration runtime has no subagent manager."))
    (multiple-value-bind (name task system-prompt max-turns max-tool-calls timeout)
        (%subagent-common-args arguments)
      (let* ((spec (orchestration-worker-spec
                    orchestration-runtime execution-context
                    :system-prompt system-prompt
                    :max-turns max-turns
                    :max-tool-calls max-tool-calls
                    :timeout timeout))
             (agent (%execution-agent execution-context))
             (parent (%parent-subagent-handle manager agent))
             (provider (%product-keyword-id (or (getf arguments :provider)
                                                (if fork-from :fork :local))))
             (parent-context (or (tool-execution-context-context execution-context)
                                 (orchestration-runtime-context orchestration-runtime)))
             (handle
               (if fork-from
                   (subagent-manager-fork
                    manager name task spec fork-from
                    :provider provider
                    :parent-name (and parent (managed-subagent-name parent))
                    :parent-context parent-context
                    :scope (and parent (managed-subagent-scope parent)))
                   (subagent-manager-spawn
                    manager name task spec
                    :provider provider
                    :parent-name (and parent (managed-subagent-name parent))
                    :parent-context parent-context
                    :scope (and parent (managed-subagent-scope parent))))))
        (%append-parent-subagent-event
         execution-context :spawned
         (list :name name
               :session-id (managed-subagent-session-id handle)
               :provider-id (managed-subagent-provider-id handle)
               :depth (managed-subagent-depth handle)
               :forked-p (managed-subagent-forked-p handle)
               :status (managed-subagent-status handle)
               :task-preview (if (> (length task) 200) (subseq task 0 200) task)))
        (%subagent-handle-status-text handle)))))

(defun product-subagent-tool-definitions ()
  "Return model-facing bounded subagent tools."
  (list
   (make-tool-definition
    :id :subagent_spawn
    :description "Spawn subagent."
    :parameters
    (list (make-tool-parameter :name :name :type 'string :required-p t)
          (make-tool-parameter :name :task :type 'string :required-p t)
          (make-tool-parameter :name :system_prompt :type '(or null string) :default nil)
          (make-tool-parameter :name :provider :type 'string :default "local")
          (make-tool-parameter :name :max_turns :type 'integer :default 4)
          (make-tool-parameter :name :max_tool_calls :type 'integer :default 8)
          (make-tool-parameter :name :timeout :type '(or null real) :default nil))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_fork
    :description "Fork subagent."
    :parameters
    (list (make-tool-parameter :name :name :type 'string :required-p t)
          (make-tool-parameter :name :task :type 'string :required-p t)
          (make-tool-parameter :name :from_session_id :type 'string :required-p t)
          (make-tool-parameter :name :system_prompt :type '(or null string) :default nil)
          (make-tool-parameter :name :provider :type 'string :default "fork")
          (make-tool-parameter :name :max_turns :type 'integer :default 4)
          (make-tool-parameter :name :max_tool_calls :type 'integer :default 8)
          (make-tool-parameter :name :timeout :type '(or null real) :default nil))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_list
    :description "List subagents."
    :parameters nil)
   (make-tool-definition
    :id :subagent_status
    :description "Subagent status."
    :parameters (list (make-tool-parameter :name :id :type 'string :required-p t)))
   (make-tool-definition
    :id :subagent_wait
    :description "Wait subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :timeout :type '(or null real) :default 30.0)))
   (make-tool-definition
    :id :subagent_message
    :description "Message subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :message :type 'string :required-p t)
          (make-tool-parameter :name :delivery :type 'string :default "steer"))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_cancel
    :description "Cancel subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :reason :type 'string :default ""))
    :side-effect-p t)
   (make-tool-definition
    :id :subagent_interrupt
    :description "Interrupt subagent."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :reason :type 'string :default ""))
    :side-effect-p t)))

(defun %product-subagent-handlers (orchestration-runtime)
  (flet ((manager ()
           (or (orchestration-runtime-subagent-manager orchestration-runtime)
               (error 'invalid-subagent-execution
                      :reason "Orchestration runtime has no subagent manager."))))
    (list
     :subagent_spawn
     (lambda (arguments execution-context)
       (%spawn-subagent-handler orchestration-runtime execution-context arguments))
     :subagent_fork
     (lambda (arguments execution-context)
       (%spawn-subagent-handler orchestration-runtime execution-context arguments
                                 :fork-from (getf arguments :from_session_id)))
     :subagent_list
     (lambda (arguments execution-context)
       (declare (ignore arguments execution-context))
       (let ((handles (subagent-manager-list (manager))))
         (if (null handles)
             "(no subagents)"
             (with-output-to-string (stream)
               (dolist (handle handles)
                 (write-string (%subagent-handle-status-text handle) stream)
                 (terpri stream))))))
     :subagent_status
     (lambda (arguments execution-context)
       (declare (ignore execution-context))
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (data (%subagent-result-data handle)))
         (with-output-to-string (stream)
           (write-string (%subagent-handle-status-text handle) stream)
           (when data
             (format stream "~%result status=~A turns=~A tool-calls=~A budget-exceeded=~A~@[ output=~A~]~@[ error=~A~]"
                     (getf data :status) (getf data :turns)
                     (getf data :tool-calls) (getf data :budget-exceeded-p)
                     (getf data :output-preview) (getf data :condition-text))))))
     :subagent_wait
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (timeout (or (getf arguments :timeout) 30.0))
              (deadline (make-platform-deadline timeout)))
         (loop
           (when (eq (managed-subagent-status handle) :settled)
             (return))
           (when (deadline-expired-p deadline)
             (return))
           (platform-sleep 0.02))
         (let* ((status (managed-subagent-status handle))
                (data (%subagent-result-data handle)))
           (when (eq status :settled)
             (%append-parent-subagent-event
              execution-context :settled
              (append (list :name (managed-subagent-name handle)
                            :session-id (managed-subagent-session-id handle)
                            :status (getf data :status :ok))
                      (when (getf data :output-preview)
                        (list :output-preview (getf data :output-preview))))))
           (with-output-to-string (stream)
             (write-string (%subagent-handle-status-text handle) stream)
             (when data
               (format stream "~%result status=~A turns=~A tool-calls=~A budget-exceeded=~A~@[ output=~A~]~@[ error=~A~]"
                       (getf data :status) (getf data :turns)
                       (getf data :tool-calls) (getf data :budget-exceeded-p)
                       (getf data :output-preview) (getf data :condition-text)))))))
     :subagent_message
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (delivery (%product-keyword-id (or (getf arguments :delivery) "steer")))
              (message (getf arguments :message)))
         (subagent-send-message handle message :delivery delivery)
         (%append-parent-subagent-event
          execution-context :message
          (list :name (managed-subagent-name handle)
                :session-id (managed-subagent-session-id handle)
                :status (managed-subagent-status handle)
                :task-preview (if (> (length message) 200)
                                  (subseq message 0 200)
                                  message)))
         (format nil "Sent ~(~A~) message to ~A."
                 delivery (managed-subagent-name handle))))
     :subagent_cancel
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (reason (or (getf arguments :reason) "")))
         (subagent-cancel handle (if (plusp (length reason)) reason "Subagent cancelled."))
         (%append-parent-subagent-event
          execution-context :cancelled
          (list :name (managed-subagent-name handle)
                :session-id (managed-subagent-session-id handle)
                :status (managed-subagent-status handle)))
         (format nil "Cancellation requested for ~A." (managed-subagent-name handle))))
     :subagent_interrupt
     (lambda (arguments execution-context)
       (let* ((handle (%find-managed-subagent (manager) (getf arguments :id)))
              (reason (or (getf arguments :reason) "")))
         (subagent-interrupt handle (if (plusp (length reason)) reason "Subagent interrupted."))
         (%append-parent-subagent-event
          execution-context :interrupted
          (list :name (managed-subagent-name handle)
                :session-id (managed-subagent-session-id handle)
                :status (managed-subagent-status handle)))
         (format nil "Interrupted ~A." (managed-subagent-name handle)))))))

(defun %workflow-by-id-or-error (orchestration-runtime workflow-id)
  (let* ((id (%product-keyword-id workflow-id))
         (registry (orchestration-runtime-workflow-registry orchestration-runtime))
         (workflow (and registry (workflow-registry-find registry id))))
    (unless workflow
      (error 'invalid-workflow-execution
             :reason (format nil "Unknown workflow ~S." id)))
    workflow))

(defun %workflow-factory-or-error (orchestration-runtime)
  (or (orchestration-runtime-workflow-agent-factory orchestration-runtime)
      (error 'invalid-workflow-execution
             :reason "No workflow agent factory is configured on this runtime.")))

(defun %workflow-step-agent-factory (orchestration-runtime workflow provider-id model)
  (let ((factory (%workflow-factory-or-error orchestration-runtime)))
    (lambda (step prompt)
      (declare (ignore prompt))
      (funcall factory
               :provider-id provider-id
               :model model
               :max-turns (or (workflow-step-max-turns step)
                              (workflow-max-turns workflow)
                              4)))))

(defun run-orchestration-workflow (orchestration-runtime workflow-id
                                   &key (input "") target provider-id model
                                        cancellation-token run-id)
  "Run WORKFLOW-ID on TARGET using the runtime workflow agent factory."
  (check-type orchestration-runtime <orchestration-runtime>)
  (unless (and provider-id model)
    (error 'invalid-workflow-execution
           :reason "Workflow execution requires an explicit provider id and model."))
  (let* ((workflow (%workflow-by-id-or-error orchestration-runtime workflow-id))
         (catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
    (run-workflow workflow
                  :input input
                  :agent-factory (%workflow-step-agent-factory
                                  orchestration-runtime workflow provider-id model)
                  :skill-registry (and catalog (skill-catalog-registry catalog))
                  :event-log target
                  :cancellation-token cancellation-token
                  :run-id run-id)))

(defun resume-orchestration-workflow (orchestration-runtime workflow-id
                                      &key run-id target provider-id model
                                           cancellation-token)
  "Resume WORKFLOW-ID run RUN-ID on TARGET using the runtime factory."
  (check-type orchestration-runtime <orchestration-runtime>)
  (unless (and provider-id model)
    (error 'invalid-workflow-execution
           :reason "Workflow resume requires an explicit provider id and model."))
  (let* ((workflow (%workflow-by-id-or-error orchestration-runtime workflow-id))
         (catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
    (resume-workflow workflow
                     :run-id run-id
                     :agent-factory (%workflow-step-agent-factory
                                     orchestration-runtime workflow provider-id model)
                     :skill-registry (and catalog (skill-catalog-registry catalog))
                     :event-log target
                     :cancellation-token cancellation-token)))

(defun %preview-text (value limit)
  (let ((text (cond
                ((stringp value) value)
                ((null value) "")
                (t (format nil "~S" value)))))
    (if (> (length text) limit) (subseq text 0 limit) text)))

(defun orchestration-workflow-result-summary (result)
  "Return a safe, deterministic plist summary for WORKFLOW-RUN-RESULT RESULT."
  (list :run-id (workflow-run-result-run-id result)
        :workflow-id (workflow-run-result-workflow-id result)
        :status (workflow-run-result-stop-reason result)
        :final-output-preview (%preview-text
                              (workflow-run-result-final-output result) 1000)
        :steps (mapcar (lambda (step-result)
                         (list :step-id (workflow-step-result-step-id step-result)
                               :status (workflow-step-result-status step-result)
                               :output-preview
                               (%preview-text (workflow-step-result-output step-result) 400)
                               :structured-output
                               (workflow-step-result-structured-output step-result)
                               :condition-text
                               (%product-render-condition
                                (workflow-step-result-condition step-result))))
                       (workflow-run-result-step-results result))
        :structured-outputs
        (mapcar (lambda (entry)
                  (list :step-id (car entry) :value (cdr entry)))
                (workflow-run-result-structured-outputs result))
        :condition-text (%product-render-condition
                         (workflow-run-result-condition result))))

(defun %render-workflow-result (result)
  (let* ((summary (orchestration-workflow-result-summary result)))
    (with-output-to-string (stream)
      (format stream "workflow ~A run ~A status=~A steps=~D~@[ condition=~A~]"
              (getf summary :workflow-id) (getf summary :run-id)
              (getf summary :status) (length (getf summary :steps))
              (getf summary :condition-text))
      (dolist (step (getf summary :steps))
        (format stream "~%  - ~A [~A]~@[ output=~A~]"
                (getf step :step-id) (getf step :status)
                (let ((output (getf step :output-preview)))
                  (and output (plusp (length output)) output)))))))

(defun %render-workflow-state (state)
  (format nil "workflow ~A run ~A [~A] next-step=~A steps=~D~@[ final=~A~]"
          (getf state :workflow-id) (getf state :run-id)
          (getf state :status) (getf state :next-step-index)
          (length (getf state :step-results))
          (%preview-text (getf state :final-output) 300)))

(defun product-workflow-tool-definitions ()
  "Return model-facing durable workflow tools."
  (list
   (make-tool-definition
    :id :workflow_list
    :description "List workflows."
    :parameters nil)
   (make-tool-definition
    :id :workflow_status
    :description "Workflow runs."
    :parameters
    (list (make-tool-parameter :name :run_id :type '(or null string) :default nil)))
   (make-tool-definition
    :id :workflow_run
    :description "Run workflow."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :input :type 'string :default ""))
    :side-effect-p t)
   (make-tool-definition
    :id :workflow_resume
    :description "Resume workflow."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :run_id :type 'string :required-p t))
    :side-effect-p t)))

(defun %product-workflow-handlers (orchestration-runtime)
  (list
   :workflow_list
   (lambda (arguments execution-context)
     (declare (ignore arguments execution-context))
     (let* ((registry (orchestration-runtime-workflow-registry orchestration-runtime))
            (workflows (and registry (workflow-registry-workflows registry))))
       (if (null workflows)
           "(no workflows)"
           (with-output-to-string (stream)
             (dolist (workflow workflows)
               (format stream "~A (~D steps)~@[ — ~A~]~%"
                       (%product-name-string (workflow-id workflow))
                       (workflow-step-count workflow)
                       (let ((description (workflow-description workflow)))
                         (and (plusp (length description)) description))))))))
   :workflow_status
   (lambda (arguments execution-context)
     (%call-with-target
      execution-context
      (lambda (target)
        (let* ((run-id (getf arguments :run_id))
               (states (if run-id
                           (let ((state (project-workflow-run target run-id)))
                             (when state (list state)))
                           (project-workflow-runs target))))
          (if (null states)
              "(no workflow runs)"
              (with-output-to-string (stream)
                (dolist (state states)
                  (write-string (%render-workflow-state state) stream)
                  (terpri stream))))))))
   :workflow_run
   (lambda (arguments execution-context)
     (let ((target (%execution-target execution-context))
           (provider (%execution-agent-provider execution-context))
           (model (%execution-agent-model execution-context)))
       (%render-workflow-result
        (run-orchestration-workflow
         orchestration-runtime (getf arguments :id)
         :input (or (getf arguments :input) "")
         :target target
         :provider-id provider
         :model model
         :cancellation-token (tool-execution-context-cancellation-token execution-context)))))
   :workflow_resume
   (lambda (arguments execution-context)
     (let ((target (%execution-target execution-context))
           (provider (%execution-agent-provider execution-context))
           (model (%execution-agent-model execution-context)))
       (%render-workflow-result
        (resume-orchestration-workflow
         orchestration-runtime (getf arguments :id)
         :run-id (getf arguments :run_id)
         :target target
         :provider-id provider
         :model model
         :cancellation-token (tool-execution-context-cancellation-token execution-context)))))))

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

;;; Combined registration

(defun orchestration-tool-definitions ()
  "Return all model-facing orchestration tool definitions."
  (append
   (list (skill-loader-tool-definition))
   (product-planning-tool-definitions)
   (task-tool-definitions)
   (%product-job-tool-definitions)
   (product-subagent-tool-definitions)
   (product-workflow-tool-definitions)))

(defun orchestration-tool-ids ()
  "Return all orchestration tool ids in definition order."
  (mapcar #'lisp-harness.tools:tool-definition-id
          (orchestration-tool-definitions)))

(defparameter +orchestration-read-tool-ids+
  '(:skill :goal_get :task_query :job_list :job_status :subagent_list
    :subagent_status :workflow_list :workflow_status))

(defun orchestration-tool-id-p (tool-id)
  "Return true when TOOL-ID is an orchestration product tool id."
  (member tool-id (orchestration-tool-ids) :test #'eq))

(defun %product-handlers (orchestration-runtime)
  (append (list :skill (skill-loader-handler
                        (orchestration-runtime-skill-catalog orchestration-runtime)))
          (%product-planning-handlers orchestration-runtime)
          (%product-task-handlers orchestration-runtime)
          (%product-job-handlers orchestration-runtime)
          (%product-subagent-handlers orchestration-runtime)
          (%product-workflow-handlers orchestration-runtime)))

(defun orchestration-register-tools (orchestration-runtime registry executor)
  "Register orchestration tool definitions, handlers, and permissions."
  (check-type orchestration-runtime <orchestration-runtime>)
  (check-type registry <tool-registry>)
  (check-type executor <tool-executor>)
  (let ((handlers (%product-handlers orchestration-runtime)))
    (dolist (definition (orchestration-tool-definitions) registry)
      (let* ((tool-id (lisp-harness.tools:tool-definition-id definition))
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

(defun orchestration-cancel-subagent (orchestration-runtime identifier &optional reason)
  "Cancel managed subagent IDENTIFIER and return its handle."
  (let* ((manager (%orchestration-require-manager orchestration-runtime))
         (handle (%find-managed-subagent manager identifier)))
    (subagent-cancel handle (or reason "Subagent cancelled."))
    handle))

(defun orchestration-interrupt-subagent (orchestration-runtime identifier &optional reason)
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

(defun orchestration-skill-text (orchestration-runtime identifier)
  "Return full lazy-loaded instructions for skill IDENTIFIER or signal UNKNOWN-SKILL."
  (check-type orchestration-runtime <orchestration-runtime>)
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

(defun orchestration-register-workflow (orchestration-runtime workflow)
  "Register or replace WORKFLOW in ORCHESTRATION-RUNTIME's workflow registry."
  (check-type orchestration-runtime <orchestration-runtime>)
  (let ((registry (orchestration-runtime-workflow-registry orchestration-runtime)))
    (unless registry
      (error 'invalid-workflow-execution
             :reason "Orchestration runtime has no workflow registry."))
    (ignore-errors (workflow-registry-remove registry (workflow-id workflow)))
    (workflow-registry-register registry workflow)))
