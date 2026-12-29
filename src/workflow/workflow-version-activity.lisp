(in-package #:ailh-workflow)

;;; Execution helpers

(defun %wv-normalize-factory (factory)
  (%normalize-workflow-factory factory))

(defun %wv-normalize-hook (hook)
  (%workflow-normalize-approval-hook hook))

(defun %wv-activity-approval-key (activity)
  (or (workflow-activity-approval-id activity)
      (workflow-activity-id activity)))

(defun %wv-results-map (results)
  (let ((table (make-hash-table :test #'equal)))
    (dolist (result results)
      (setf (gethash (getf result :activity-id) table) result))
    table))

(defun %wv-results-list (workflow-version results-map)
  (loop for activity in (workflow-version-activities workflow-version)
        for result = (gethash (workflow-activity-id activity) results-map)
        when result collect result))

(defun %wv-outputs-context (workflow-version results-map)
  (let ((outputs '())
        (structured '())
        (previous "")
        (final-output ""))
    (dolist (activity (workflow-version-activities workflow-version))
      (let ((result (gethash (workflow-activity-id activity) results-map)))
        (when (and result (eq (getf result :status) :completed))
          (let ((output (or (getf result :output) "")))
            (setf outputs (append outputs
                                  (list (cons (workflow-activity-id activity) output)))
                  previous output
                  final-output output)
            (when (getf result :structured-output)
              (setf structured
                    (append structured
                            (list (cons (workflow-activity-id activity)
                                        (getf result :structured-output))))))))))
    (values outputs previous final-output structured)))

(defun %wv-render-activity-prompt (activity workflow-version input previous
                                         outputs skill-registry)
  (declare (ignore workflow-version))
  (let* ((template (or (workflow-activity-prompt activity) ""))
         (rendered (render-workflow-prompt template
                                           :input input
                                           :previous previous
                                           :outputs outputs))
         (skill-id (workflow-activity-skill-id activity)))
    (if (null skill-id)
        rendered
        (let* ((registry (or skill-registry
                             (error 'skill-registry-missing)))
               (skill (resolve-skill registry skill-id)))
          (render-skill-prompt skill rendered)))))

(defun %wv-activity-context (workflow-version activity index run-id input
                                          previous outputs prompt now budget
                                          cancellation-token attempt)
  (list :workflow-id (workflow-version-id workflow-version)
        :version (workflow-version-version workflow-version)
        :run-id run-id
        :activity-id (workflow-activity-id activity)
        :index index
        :kind (workflow-activity-kind activity)
        :input input
        :previous previous
        :outputs (%copy-data outputs)
        :prompt prompt
        :attempt attempt
        :now now
        :budget budget
        :cancellation-token cancellation-token
        :metadata (workflow-activity-metadata activity)))

(defun %wv-condition-accepts-p (activity context)
  (let ((condition (workflow-activity-condition activity)))
    (if (null condition)
        t
        (if (funcall condition context) t nil))))

(defun %wv-parse-output (activity output)
  (parse-workflow-output (workflow-activity-output-parser activity) activity output))

(defun %wv-dispatcher-result (value)
  (cond
    ((typep value 'workflow-activity-result)
     (list :status (workflow-activity-result-status value)
           :output (workflow-activity-result-output value)
           :structured-output (workflow-activity-result-structured-output value)
           :condition (workflow-activity-result-condition value)
           :condition-text (workflow-activity-result-condition-text value)
           :agent-run-result (workflow-activity-result-agent-run-result value)
           :waiting-kind (workflow-activity-result-waiting-kind value)
           :waiting-for (workflow-activity-result-waiting-for value)
           :resume-at nil))
    ((%plist-p value)
     (list :status (getf value :status :completed)
           :output (getf value :output)
           :structured-output (getf value :structured-output)
           :condition (getf value :condition)
           :condition-text (getf value :condition-text)
           :waiting-kind (getf value :waiting-kind)
           :waiting-for (getf value :waiting-for)
           :resume-at (getf value :resume-at)))
    (t
     (list :status :completed
           :output (if (stringp value)
                       value
                       (if (null value) "" (format nil "~A" value)))))))

(defun %wv-run-attempt (workflow-version activity index run-id input previous
                                          outputs prompt skill-registry
                                          agent-factory approval-hook
                                          security-manager principal
                                          approval-decisions signal-values now
                                          budget cancellation-token attempt
                                          security-pipeline
                                          &key activity-dispatcher
                                            workflow-registry event-log
                                            task-service task-context)
  (declare (ignore event-log task-service task-context))
  (let ((kind (workflow-activity-kind activity)))
    (labels ((activity-ctx ()
               (append
                (%wv-activity-context
                 workflow-version activity index run-id input
                 previous outputs prompt now budget cancellation-token attempt)
                (list :workflow-id (workflow-version-id workflow-version)
                      :version (workflow-version-version workflow-version)
                      :run-id run-id
                      :activity activity)))
             (run-agent-once (agent-prompt)
               (let* ((factory (%wv-normalize-factory agent-factory))
                      (agent (funcall factory activity agent-prompt)))
                 (unless (typep agent 'agent)
                   (error 'invalid-workflow-execution
                          :reason
                          (format nil "Agent factory for activity ~S returned ~S, not an AGENT."
                                  (workflow-activity-id activity) agent)))
                 (conversation-append-message (agent-conversation agent)
                                              (make-user-message agent-prompt))
                 (let* ((max-turns (or (workflow-activity-max-turns activity)
                                       (workflow-version-max-turns workflow-version)))
                        (run-result
                          (cond
                            (cancellation-token
                             (if max-turns
                                 (run-agent agent :max-turns max-turns
                                            :cancellation-token cancellation-token)
                                 (run-agent agent :cancellation-token cancellation-token)))
                            (max-turns (run-agent agent :max-turns max-turns))
                            (t (run-agent agent))))
                        (stop-reason (agent-run-result-stop-reason run-result)))
                   (if (or (eq stop-reason :cancelled)
                           (and cancellation-token
                                (cancellation-token-cancelled-p cancellation-token)))
                       (list :status :cancelled
                             :agent-run-result run-result
                             :condition-text (or (and cancellation-token
                                                       (cancellation-token-reason
                                                        cancellation-token))
                                                 "Activity cancelled."))
                       (let ((final-message (agent-run-result-final-message run-result)))
                         (list :status :completed
                               :output (if final-message
                                           (message-content final-message)
                                           "")
                               :agent-run-result run-result))))))
             (invoke-local-handler (handler)
               (let ((value (funcall handler (activity-ctx))))
                 (list :status :completed
                       :output (if (stringp value)
                                   value
                                   (if (null value) "" (format nil "~A" value)))
                       :structured-output (if value
                                              (if (stringp value) nil value)
                                              nil))))
             (dispatch-or-local (handler-fn)
               (if activity-dispatcher
                   (%wv-dispatcher-result
                    (funcall activity-dispatcher activity (activity-ctx)))
                   (invoke-local-handler handler-fn))))
      (handler-case
          (cond
            ((eq kind :timer)
             (let ((due-at (workflow-activity-due-at activity)))
               (if (< now due-at)
                   (list :status :waiting :waiting-kind :timer
                         :waiting-for :timer :resume-at due-at)
                   (list :status :completed
                         :output (or (workflow-activity-output activity)
                                     "timer fired")))))
            ((eq kind :signal)
             (let* ((signal-id (workflow-activity-signal-id activity))
                    (entry (assoc signal-id signal-values :test #'equal))
                    (expires-at (workflow-activity-approval-expires-at activity)))
               (cond
                 (entry
                  (let ((payload (cdr entry)))
                    (list :status :completed
                          :output (if (stringp payload)
                                      payload
                                      (format nil "~A" payload))
                          :structured-output (and (not (stringp payload))
                                                  (%copy-data payload)))))
                 ((and expires-at (>= now expires-at))
                  (let ((condition
                          (make-condition 'workflow-deadline-exceeded
                                          :workflow-id (workflow-version-id workflow-version)
                                          :deadline expires-at :now now
                                          :reason "Signal wait timed out.")))
                    (list :status :failed
                          :condition condition
                          :condition-text (princ-to-string condition))))
                 (t
                  (list :status :waiting :waiting-kind :signal
                        :waiting-for signal-id :resume-at nil)))))
            ((eq kind :external-event)
             (let* ((signal-id (workflow-activity-signal-id activity))
                    (entry (assoc signal-id signal-values :test #'equal)))
               (if entry
                   (let ((payload (cdr entry)))
                     (list :status :completed
                           :output (if (stringp payload)
                                       payload
                                       (format nil "~A" payload))
                           :structured-output (and (not (stringp payload))
                                                   (%copy-data payload))))
                   (list :status :waiting :waiting-kind :signal
                         :waiting-for signal-id :resume-at nil))))
            ((member kind '(:approval :human-task) :test #'eq)
             (let* ((key (if (eq kind :human-task)
                             (or (workflow-activity-approval-id activity)
                                 (workflow-activity-signal-id activity)
                                 (workflow-activity-id activity))
                             (%wv-activity-approval-key activity)))
                    (decision (assoc key approval-decisions :test #'equal))
                    (expires-at (workflow-activity-approval-expires-at activity))
                    (correlation-id
                      (or (and decision (getf (cdr decision) :correlation-id))
                          (format nil "workflow-~A-~A-approval-~A"
                                  (workflow-version-id workflow-version)
                                  run-id key)))
                    (resolved-approval
                      (when decision
                        (list :approved-p (and (getf (cdr decision) :approved-p) t)
                              :reason (getf (cdr decision) :reason))))
                    (hook-info-function
                      (lambda (security-approval-request)
                        (declare (ignore security-approval-request))
                        (list :workflow-id (workflow-version-id workflow-version)
                              :version (workflow-version-version workflow-version)
                              :run-id run-id
                              :activity-id (workflow-activity-id activity)
                              :activity-index index
                              :kind kind
                              :prompt prompt
                              :input input)))
                    (request-metadata
                      (list :component :orchestration
                            :workflow-id (workflow-version-id workflow-version)
                            :version (workflow-version-version workflow-version)
                            :run-id run-id
                            :activity-id (workflow-activity-id activity)
                            :approval-key key
                            :correlation-id correlation-id))
                    (expected-hash
                      (compute-approval-action-hash
                       (workflow-version-id workflow-version)
                       key
                       (list :prompt prompt :input input
                             :activity-id (workflow-activity-id activity))
                       :definition-version (workflow-version-version workflow-version)
                       :target-resource key
                       :principal-id principal
                       :action-summary prompt))
                    (binding-invalid-p
                      (and decision
                           (or (and (getf (cdr decision) :action-hash)
                                    (not (equal (getf (cdr decision) :action-hash)
                                                expected-hash)))
                               (and (getf (cdr decision) :definition-version)
                                    (not (equal
                                          (getf (cdr decision) :definition-version)
                                          (workflow-version-version workflow-version))))
                               (and (getf (cdr decision) :resource)
                                    (not (equal (getf (cdr decision) :resource)
                                                key)))
                               (and (getf (cdr decision) :principal)
                                    (not (equal (getf (cdr decision) :principal)
                                                principal))))))
                    (expired-p
                      (and expires-at (>= now expires-at))))
               (cond
                 (binding-invalid-p
                  (list :status :approval-denied
                        :condition-text
                        "Approval binding does not match the requested operation."))
                 (expired-p
                  (let ((condition
                          (make-condition 'workflow-approval-expired
                                          :workflow-id (workflow-version-id workflow-version)
                                          :approval-id key
                                          :expires-at expires-at
                                          :reason "Approval request expired.")))
                    (list :status :approval-denied
                          :condition condition
                          :condition-text (princ-to-string condition))))
                 (t
                  (let* ((result
                           (if (eq kind :human-task)
                               (if resolved-approval
                                   (list :allowed-p
                                         (and (getf resolved-approval :approved-p) t)
                                         :reason (getf resolved-approval :reason))
                                   (list :allowed-p nil :required-p t))
                               (%workflow-authorize-approval
                                security-manager principal
                                (and (null resolved-approval) approval-hook)
                                (if (or resolved-approval approval-hook) :ask :defer)
                                hook-info-function
                                :action :workflow-approval
                                :resource key
                                :requires-approval-p t
                                :metadata request-metadata
                                :resolved-approval resolved-approval
                                :security-pipeline security-pipeline)))
                         (emit-decision-event-p
                           (and (null resolved-approval)
                                (not (eq kind :human-task))
                                (security-decision-result-approval-required-p result)))
                         (decision-event
                           (when emit-decision-event-p
                             (list :action :approval-decided
                                   :run-id run-id
                                   :activity-id key
                                   :approved-p
                                   (and (security-decision-result-approval-approved-p
                                         result)
                                        t)
                                   :reason
                                   (security-decision-result-approval-reason result)
                                   :correlation-id
                                   (security-decision-result-correlation-id result)))))
                    (cond
                      ((or (and (eq kind :human-task)
                                (getf result :allowed-p))
                           (and (not (eq kind :human-task))
                                (security-decision-result-allowed-p result)))
                       (let ((reason (or (and (eq kind :human-task)
                                              (getf result :reason))
                                         (and (not (eq kind :human-task))
                                              (security-decision-result-approval-reason
                                               result))
                                         "approved")))
                         (list :status :completed
                               :output reason
                               :events (and decision-event (list decision-event)))))
                      ((and (eq kind :human-task)
                            (not resolved-approval))
                       (list :status :waiting :waiting-kind :human-task
                             :waiting-for key :resume-at nil))
                      ((and (not (eq kind :human-task))
                            (security-decision-result-approval-required-p result)
                            (not (security-decision-result-approval-resolved-p result)))
                       (list :status :waiting :waiting-kind :approval
                             :waiting-for key :resume-at nil))
                      (t
                       (let ((reason
                               (or (and (eq kind :human-task)
                                        (getf result :reason))
                                   (and (not (eq kind :human-task))
                                        (security-decision-result-approval-reason result))
                                   (and (not (eq kind :human-task))
                                        (policy-decision-reason
                                         (security-decision-result-decision result)))
                                   "Approval denied.")))
                         (list :status :approval-denied
                               :condition-text reason
                               :events (and decision-event (list decision-event)))))))))))
            ((member kind '(:handler :function :transform :compensation)
                     :test #'eq)
             (let ((handler (workflow-activity-handler activity)))
               (unless handler
                 (error 'invalid-workflow-activity
                        :reason (format nil "~A activity ~S requires a handler."
                                        kind (workflow-activity-id activity))))
               (dispatch-or-local handler)))
            ((eq kind :tool)
             (let ((handler (workflow-activity-handler activity))
                   (tool-id (workflow-activity-tool-id activity)))
               (cond
                 (handler (dispatch-or-local handler))
                 ((and activity-dispatcher tool-id)
                  (%wv-dispatcher-result
                   (funcall activity-dispatcher activity (activity-ctx))))
                 (t
                  (error 'invalid-workflow-activity
                         :reason (format nil "Tool activity ~S requires a handler or registered dispatcher."
                                         (workflow-activity-id activity)))))))
            ((eq kind :agent)
             (if activity-dispatcher
                 (%wv-dispatcher-result
                  (funcall activity-dispatcher activity (activity-ctx)))
                 (run-agent-once prompt)))
            ((eq kind :loop)
             (let* ((max-iterations (or (workflow-activity-max-iterations activity) 1))
                    (until (workflow-activity-until activity))
                    (handler (workflow-activity-handler activity))
                    (iteration-results '())
                    (last-output "")
                    (stopped nil))
               (loop for iteration from 1 to max-iterations
                     while (not stopped)
                     do (let* ((iteration-prompt
                                 (format nil "~A" (or prompt "")))
                               (iteration-context
                                 (append (activity-ctx)
                                         (list :iteration iteration
                                               :iteration-prompt iteration-prompt)))
                               (result
                                 (cond
                                   (handler
                                    (let ((value (funcall handler iteration-context)))
                                      (if (stringp value)
                                          value
                                          (if (null value) "" (format nil "~A" value)))))
                                   (t
                                    (let ((agent-result (run-agent-once iteration-prompt)))
                                      (unless (eq (getf agent-result :status) :completed)
                                        (return-from %wv-run-attempt agent-result))
                                      (or (getf agent-result :output) ""))))))
                          (setf last-output result)
                          (push result iteration-results)
                          (when (and until
                                     (handler-case
                                         (funcall until
                                                  (append iteration-context
                                                          (list :output result
                                                                :result result)))
                                       (error () nil)))
                            (setf stopped t))))
               (list :status :completed
                     :output last-output
                     :structured-output (nreverse iteration-results))))
            ((eq kind :subworkflow)
             (let ((handler (workflow-activity-handler activity))
                   (target-id (workflow-activity-subworkflow-id activity)))
               (cond
                 ((and handler (null workflow-registry))
                  (dispatch-or-local handler))
                 ((null target-id)
                  (error 'invalid-workflow-activity
                         :reason "Subworkflow activity requires :subworkflow-id or handler."))
                 (t
                  (let* ((child-input (if (and prompt (plusp (length prompt)))
                                          prompt
                                          input))
                         (child-run-id (format nil "~A:~A" run-id
                                               (workflow-instance-key-string
                                                (workflow-activity-id activity)))))
                    (cond
                      ((typep workflow-registry 'workflow-service)
                       (let* ((child-instance
                                (workflow-create-instance
                                 workflow-registry target-id child-input
                                 (list :run-id child-run-id
                                       :principal principal
                                       :now now
                                       :metadata (list :parent-workflow-id
                                                       (workflow-version-id workflow-version)
                                                       :parent-run-id run-id))))
                              (started (workflow-start workflow-registry
                                                       (workflow-id child-instance)
                                                       (list :principal principal :now now))))
                         (let ((child-result (workflow-instance-result started)))
                           (if child-result
                               (list :status (case (workflow-version-run-result-stop-reason
                                                    child-result)
                                               (:completed :completed)
                                               (:waiting :waiting)
                                               (:cancelled :cancelled)
                                               (otherwise :failed))
                                     :output (workflow-version-run-result-final-output
                                              child-result)
                                     :condition-text
                                     (and (eq (workflow-version-run-result-stop-reason
                                               child-result)
                                              :failed)
                                          "Subworkflow failed."))
                               (list :status :waiting :waiting-kind :subworkflow
                                     :waiting-for (workflow-id child-instance))))))
                      ((typep workflow-registry 'workflow-version-registry)
                       (let ((child-version
                               (workflow-version-find workflow-registry target-id)))
                         (unless child-version
                           (error 'invalid-workflow-execution
                                  :reason (format nil "Unknown subworkflow ~S." target-id)))
                         (let ((child-result
                                 (run-workflow-version
                                  child-version
                                  :input child-input
                                  :run-id child-run-id
                                  :agent-factory agent-factory
                                  :skill-registry skill-registry
                                  :cancellation-token cancellation-token
                                  :approval-hook approval-hook
                                  :security-manager security-manager
                                  :security-pipeline security-pipeline
                                  :principal principal
                                  :now now
                                  :budget budget)))
                           (list :status (case (workflow-version-run-result-stop-reason
                                                child-result)
                                           (:completed :completed)
                                           (:waiting :waiting)
                                           (:cancelled :cancelled)
                                           (otherwise :failed))
                                 :output (workflow-version-run-result-final-output
                                          child-result)
                                 :waiting-kind (workflow-version-run-result-waiting-kind
                                                child-result)
                                 :waiting-for (workflow-version-run-result-waiting-for
                                               child-result)
                                 :resume-at (workflow-version-run-result-resume-at
                                             child-result)
                                 :condition-text (and (eq (workflow-version-run-result-stop-reason
                                                           child-result)
                                                          :failed)
                                                      "Subworkflow failed.")))))
                      ((typep workflow-registry 'workflow-registry)
                       (let ((child-workflow
                               (workflow-registry-find workflow-registry target-id)))
                         (unless child-workflow
                           (error 'invalid-workflow-execution
                                  :reason (format nil "Unknown subworkflow ~S." target-id)))
                         (let ((child-result
                                 (run-workflow
                                  child-workflow
                                  :input child-input
                                  :run-id child-run-id
                                  :agent-factory agent-factory
                                  :skill-registry skill-registry
                                  :cancellation-token cancellation-token
                                  :approval-hook approval-hook
                                  :security-manager security-manager
                                  :security-pipeline security-pipeline
                                  :principal principal)))
                           (list :status (case (workflow-run-result-stop-reason
                                                child-result)
                                           (:completed :completed)
                                           (:waiting :waiting)
                                           (:cancelled :cancelled)
                                           (otherwise :failed))
                                 :output (workflow-run-result-final-output
                                          child-result)
                                 :condition-text (and (not (eq (workflow-run-result-stop-reason
                                                                 child-result)
                                                                :completed))
                                                      "Subworkflow did not complete.")))))
                      (t
                       (error 'invalid-workflow-execution
                              :reason "Subworkflow activity requires a workflow registry, service, or handler."))))))))
            (t
             (error 'invalid-workflow-activity
                    :reason (format nil "Unsupported workflow activity kind ~S." kind))))
        (agent-cancelled (condition)
          (list :status :cancelled
                :condition condition
                :condition-text (princ-to-string condition)))
        (tool-execution-cancelled (condition)
          (list :status :cancelled
                :condition condition
                :condition-text (princ-to-string condition)))
        (workflow-activity-indeterminate (condition)
          (list :status :indeterminate
                :condition condition
                :condition-text (princ-to-string condition)))
        (workflow-approval-expired (condition)
          (list :status :approval-denied
                :condition condition
                :condition-text (princ-to-string condition)))
        (workflow-deadline-exceeded (condition)
          (list :status :failed
                :condition condition
                :condition-text (princ-to-string condition)))))))

(defun %wv-cancelled-token-p (token)
  (and token (cancellation-token-cancelled-p token)))

(defun %wv-run-activity (workflow-version activity index run-id input previous
                                          outputs prompt skill-registry agent-factory
                                          approval-hook security-manager principal
                                          approval-decisions signal-values
                                          now budget cancellation-token
                                          security-pipeline
                                          &key activity-dispatcher workflow-registry
                                            event-log task-service task-context)
  (let* ((events '())
         (attempt 0)
         (policy (workflow-activity-retry-policy activity))
         (max-attempts (if policy
                           (retry-max-attempts policy)
                           (workflow-activity-max-attempts activity)))
         (retry-if (if policy
                       (lambda (condition)
                         (and (retryable-error-p policy condition)
                              (let ((explicit (workflow-activity-retry-if activity)))
                                (if explicit
                                    (handler-case (funcall explicit condition)
                                      (error () nil))
                                    t))))
                       (workflow-activity-retry-if activity)))
         (timeout (workflow-activity-timeout activity))
         (result nil))
    (when budget
      (handler-case
          (charge-budget budget :turns :amount 1 :now now)
        (orchestration-budget-exceeded (condition)
          (return-from %wv-run-activity
            (list :activity-id (workflow-activity-id activity)
                  :index index
                  :kind (workflow-activity-kind activity)
                  :status :budget-exceeded
                  :attempts 0
                  :prompt prompt
                  :output nil
                  :structured-output nil
                  :condition condition
                  :condition-text (princ-to-string condition)
                  :events events
                  :waiting-kind nil
                  :waiting-for nil
                  :resume-at nil)))))
    (loop while (< attempt max-attempts)
          do (incf attempt)
             (when (%wv-cancelled-token-p cancellation-token)
               (setf result
                     (list :status :cancelled
                           :condition-text (or (cancellation-token-reason cancellation-token)
                                               "Activity cancelled.")))
               (return))
             (handler-case
                 (let ((attempt-result
                         (let ((invoke
                                 (lambda ()
                                   (%wv-run-attempt
                                    workflow-version activity index run-id input
                                    previous outputs prompt skill-registry agent-factory
                                    approval-hook security-manager principal
                                    approval-decisions signal-values now
                                    budget cancellation-token attempt
                                    security-pipeline
                                    :activity-dispatcher activity-dispatcher
                                    :workflow-registry workflow-registry
                                    :event-log event-log
                                    :task-service task-service
                                    :task-context task-context))))
                           (if timeout
                               (call-with-platform-timeout timeout invoke)
                               (funcall invoke)))))
                   (when (getf attempt-result :events)
                     (setf events
                           (append events (getf attempt-result :events))))
                   (cond
                     ((member (getf attempt-result :status)
                              '(:waiting :approval-denied :cancelled :indeterminate
                                :denied :timed-out)
                              :test #'eq)
                      (setf result attempt-result)
                      (return))
                     ((eq (getf attempt-result :status) :completed)
                      (let* ((output (or (getf attempt-result :output) ""))
                             (structured
                               (handler-case (%wv-parse-output activity output)
                                 (error (condition)
                                   (setf (getf attempt-result :status) :failed
                                         (getf attempt-result :condition) condition
                                         (getf attempt-result :condition-text)
                                         (princ-to-string condition))
                                   nil))))
                        (unless (eq (getf attempt-result :status) :failed)
                          (setf (getf attempt-result :output) output
                                (getf attempt-result :structured-output) structured)
                          (setf result attempt-result)
                          (return))))
                     (t
                      (setf result attempt-result))))
               (platform-timeout (condition)
                 (setf result
                       (list :status :failed
                             :condition condition
                             :condition-text (princ-to-string condition))))
               (agent-cancelled (condition)
                 (setf result (list :status :cancelled
                                    :condition condition
                                    :condition-text (princ-to-string condition)))
                 (return))
               (tool-execution-cancelled (condition)
                 (setf result (list :status :cancelled
                                    :condition condition
                                    :condition-text (princ-to-string condition)))
                 (return))
               (orchestration-budget-exceeded (condition)
                 (setf result (list :status :budget-exceeded
                                    :condition condition
                                    :condition-text (princ-to-string condition)))
                 (return))
               (error (condition)
                 (setf result (list :status :failed
                                    :condition condition
                                    :condition-text (princ-to-string condition)))))
             (when (and (< attempt max-attempts)
                        (or (null retry-if)
                            (handler-case
                                (funcall retry-if
                                         (or (getf result :condition)
                                             (make-condition
                                              'invalid-workflow-execution
                                              :reason
                                              (or (getf result :condition-text)
                                                  "Activity failed."))))
                              (error () nil))))
               (let ((delay (if policy
                                (retry-delay-for-attempt policy attempt)
                                (workflow-activity-retry-delay activity))))
                 (push (list :action :activity-retry
                             :run-id run-id
                             :activity-id (workflow-activity-id activity)
                             :index index
                             :attempt attempt
                             :next-attempt (1+ attempt)
                             :condition-text (getf result :condition-text)
                             :delay delay)
                       events)
                 (when (> delay 0)
                   (platform-sleep delay)))
               (setf result nil))
             (unless (null result)
               (return)))
    (let ((final (or result
                     (list :status :failed
                           :condition-text "Activity did not produce a result."))))
      (list :activity-id (workflow-activity-id activity)
            :index index
            :kind (workflow-activity-kind activity)
            :status (getf final :status)
            :attempts attempt
            :prompt prompt
            :output (getf final :output)
            :structured-output (getf final :structured-output)
            :condition (getf final :condition)
            :condition-text (getf final :condition-text)
            :agent-run-result (getf final :agent-run-result)
            :waiting-kind (getf final :waiting-kind)
            :waiting-for (getf final :waiting-for)
            :resume-at (getf final :resume-at)
            :events events))))
