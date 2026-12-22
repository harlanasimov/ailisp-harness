(in-package #:lisp-harness.orchestration)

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

