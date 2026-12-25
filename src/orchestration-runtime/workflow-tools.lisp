(in-package #:ailh-orchestration-runtime)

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

(defun %workflow-security-pipeline (orchestration-runtime)
  (let ((context (orchestration-runtime-context orchestration-runtime)))
    (when context
      (multiple-value-bind (service found-p)
          (context-resolve-service context :security-pipeline)
        (and found-p service)))))

(defmethod run-orchestration-workflow (orchestration-runtime workflow-id
                                   &key (input "") target provider-id model
                                        cancellation-token run-id)
  "Run WORKFLOW-ID on TARGET using the runtime workflow agent factory."
  (check-type orchestration-runtime orchestration-runtime)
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
                  :run-id run-id
                  :security-pipeline
                  (%workflow-security-pipeline orchestration-runtime))))

(defmethod resume-orchestration-workflow (orchestration-runtime workflow-id
                                      &key run-id target provider-id model
                                           cancellation-token)
  "Resume WORKFLOW-ID run RUN-ID on TARGET using the runtime factory."
  (check-type orchestration-runtime orchestration-runtime)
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
                     :cancellation-token cancellation-token
                     :security-pipeline
                     (%workflow-security-pipeline orchestration-runtime))))

(defun %preview-text (value limit)
  (let ((text (cond
                ((stringp value) value)
                ((null value) "")
                (t (format nil "~S" value)))))
    (if (> (length text) limit) (subseq text 0 limit) text)))

(defmethod orchestration-workflow-result-summary (result)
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

