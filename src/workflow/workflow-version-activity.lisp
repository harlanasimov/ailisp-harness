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
  (let ((parser (workflow-activity-output-parser activity)))
    (when parser (funcall parser activity output))))

(defun %wv-run-attempt (workflow-version activity index run-id input previous
                                          outputs prompt skill-registry
                                          agent-factory approval-hook
                                          security-manager principal
                                          approval-decisions signal-values now
                                          budget cancellation-token attempt
                                          security-pipeline)
  (declare (ignore skill-registry))
  (let ((kind (workflow-activity-kind activity)))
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
          ((eq kind :approval)
           (let* ((key (%wv-activity-approval-key activity))
                  (decision (assoc key approval-decisions :test #'equal))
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
                            :kind :approval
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
                  (result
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
                     :security-pipeline security-pipeline))
                  (emit-decision-event-p
                    (and (null resolved-approval)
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
               ((security-decision-result-allowed-p result)
                (let ((reason (or (security-decision-result-approval-reason result)
                                  "approved")))
                  (list :status :completed
                        :output reason
                        :events (and decision-event (list decision-event)))))
               ((and (security-decision-result-approval-required-p result)
                     (not (security-decision-result-approval-resolved-p result)))
                (list :status :waiting :waiting-kind :approval
                      :waiting-for key :resume-at nil))
               (t
                (let ((reason
                        (or (security-decision-result-approval-reason result)
                            (policy-decision-reason
                             (security-decision-result-decision result))
                            "Approval denied.")))
                  (list :status :approval-denied
                        :condition-text reason
                        :events (and decision-event (list decision-event))))))))
          ((eq kind :handler)
           (let* ((handler (workflow-activity-handler activity))
                  (context (%wv-activity-context
                            workflow-version activity index run-id input
                            previous outputs prompt now budget
                            cancellation-token attempt))
                  (value (funcall handler context)))
             (list :status :completed
                   :output (if (stringp value)
                               value
                               (if (null value) "" (format nil "~A" value))))))
          ((eq kind :agent)
           (let* ((factory (%wv-normalize-factory agent-factory))
                  (agent (funcall factory activity prompt)))
             (unless (typep agent 'agent)
               (error 'invalid-workflow-execution
                      :reason
                      (format nil "Agent factory for activity ~S returned ~S, not an AGENT."
                              (workflow-activity-id activity) agent)))
             (conversation-append-message (agent-conversation agent)
                                          (make-user-message prompt))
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
          (t
           (error 'invalid-workflow-activity
                  :reason (format nil "Unsupported workflow activity kind ~S." kind))))
      (agent-cancelled (condition)
        (list :status :cancelled :condition-text (princ-to-string condition)))
      (tool-execution-cancelled (condition)
        (list :status :cancelled :condition-text (princ-to-string condition))))))

(defun %wv-cancelled-token-p (token)
  (and token (cancellation-token-cancelled-p token)))

(defun %wv-run-activity (workflow-version activity index run-id input previous
                                          outputs prompt skill-registry agent-factory
                                          approval-hook security-manager principal
                                          approval-decisions signal-values
                                          now budget cancellation-token
                                          security-pipeline)
  (let ((events '())
        (attempt 0)
        (max-attempts (workflow-activity-max-attempts activity))
        (retry-if (workflow-activity-retry-if activity))
        (delay (workflow-activity-retry-delay activity))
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
                         (if timeout
                             (call-with-platform-timeout
                              timeout
                              (lambda ()
                                (%wv-run-attempt
                                 workflow-version activity index run-id input
                                 previous outputs prompt skill-registry agent-factory
                                 approval-hook security-manager principal
                                 approval-decisions signal-values now
                                 budget cancellation-token attempt
                                 security-pipeline)))
                             (%wv-run-attempt
                              workflow-version activity index run-id input
                              previous outputs prompt skill-registry agent-factory
                              approval-hook security-manager principal
                              approval-decisions signal-values now
                              budget cancellation-token attempt
                              security-pipeline))))
                   (when (getf attempt-result :events)
                     (setf events
                           (append events (getf attempt-result :events))))
                   (cond
                     ((member (getf attempt-result :status)
                              '(:waiting :approval-denied :cancelled)
                              :test #'eq)
                      (setf result attempt-result)
                      (return))
                     ((eq (getf attempt-result :status) :completed)
                      (let* ((output (or (getf attempt-result :output) ""))
                             (structured
                               (handler-case (%wv-parse-output activity output)
                                 (error (condition)
                                   (setf (getf attempt-result :status) :failed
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
                             :condition-text (princ-to-string condition))))
               (agent-cancelled (condition)
                 (setf result (list :status :cancelled
                                    :condition-text (princ-to-string condition)))
                 (return))
               (tool-execution-cancelled (condition)
                 (setf result (list :status :cancelled
                                    :condition-text (princ-to-string condition)))
                 (return))
               (orchestration-budget-exceeded (condition)
                 (setf result (list :status :budget-exceeded
                                    :condition-text (princ-to-string condition)))
                 (return))
               (error (condition)
                 (setf result (list :status :failed
                                    :condition-text (princ-to-string condition)))))
             (when (and (< attempt max-attempts)
                        (or (null retry-if)
                            (handler-case
                                (funcall retry-if
                                         (make-condition 'invalid-workflow-execution
                                                         :reason
                                                         (or (getf result :condition-text)
                                                             "Activity failed.")))
                              (error () nil))))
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
                 (platform-sleep delay))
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
            :condition-text (getf final :condition-text)
            :agent-run-result (getf final :agent-run-result)
            :waiting-kind (getf final :waiting-kind)
            :waiting-for (getf final :waiting-for)
            :resume-at (getf final :resume-at)
            :events events))))

