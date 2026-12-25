(in-package #:ailh-workflow)

(defun %workflow-cancelled-token-p (token)
  (and token (cancellation-token-cancelled-p token)))

(defun %workflow-cancelled-condition (token)
  (make-condition 'workflow-cancelled
                  :reason (or (and token (cancellation-token-reason token))
                              "Workflow was cancelled.")))

(defun %workflow-approval-call (hook info)
  (multiple-value-bind (approved reason) (funcall hook info)
    (values (and approved t)
            (cond ((stringp reason) reason)
                  ((null reason) (if approved nil "Denied by workflow approval hook."))
                  (t (princ-to-string reason))))))

(defun %workflow-normalize-approval-hook (hook)
  (cond
    ((null hook) nil)
    ((functionp hook) hook)
    ((and (symbolp hook) (fboundp hook)) (symbol-function hook))
    (t
     (error 'invalid-workflow-execution
            :reason (format nil "Approval hook must be NIL, a function, or fbound symbol, got ~S."
                            hook)))))

(defclass workflow-security-approval-hook (security-approval-hook)
  ((approval-function :initarg :approval-function
                      :reader %workflow-security-approval-function)
   (info-function :initarg :info-function
                  :reader %workflow-security-info-function))
  (:documentation "Bridge from the centralized security approval protocol to a workflow approval hook."))

(defmethod request-security-approval ((hook workflow-security-approval-hook) request)
  (multiple-value-bind (approved reason)
      (%workflow-approval-call
       (%workflow-security-approval-function hook)
       (funcall (%workflow-security-info-function hook) request))
    (values approved reason)))

(defun %workflow-authorize-approval (security-manager principal approval-function
                                     approval-policy info-function
                                     &key action resource requires-approval-p
                                       metadata resolved-approval security-pipeline)
  (let* ((request
           (make-security-request
            :principal principal
            :action (or action :workflow-approval)
            :resource resource
            :requires-approval-p
            (and (or requires-approval-p approval-function) t)
            :metadata metadata))
         (pipeline
           (apply #'security-decision-pipeline-for-context nil
                  :security-manager security-manager
                  :security-pipeline security-pipeline
                  (append
                   (when approval-function
                     (list :approval-hook
                           (make-instance 'workflow-security-approval-hook
                                          :approval-function approval-function
                                          :info-function info-function)))
                   (list :approval-policy approval-policy)))))
    (authorize-security-request
     pipeline request
     :resolved-approval resolved-approval
     :force-approval-p
     (and (or requires-approval-p approval-function) t))))

(defun %workflow-make-run-result (workflow run-id stop-reason results final-output
                                          condition structured-outputs)
  (make-instance 'workflow-run-result
                 :workflow-id (workflow-id workflow)
                 :run-id run-id
                 :stop-reason stop-reason
                 :step-results (copy-list results)
                 :final-output final-output
                 :condition condition
                 :structured-outputs (copy-list structured-outputs)))

(defun %workflow-step-result-from-projection (workflow result)
  (let* ((step-id (getf result :step-id))
         (step (workflow-find-step workflow step-id)))
    (make-instance 'workflow-step-result
                   :step step
                   :step-id step-id
                   :index (getf result :index)
                   :prompt (getf result :prompt)
                   :output (getf result :output)
                   :agent-run-result nil
                   :status (getf result :status :ok)
                   :condition nil
                   :structured-output (getf result :structured-output))))

(defun %workflow-state-outputs (results)
  (let ((outputs '()))
    (dolist (result results)
      (when (and (eq (getf result :status :ok) :ok)
                 (getf result :step-id))
        (setf outputs (append outputs
                              (list (cons (getf result :step-id)
                                          (or (getf result :output) "")))))))
    outputs))

(defun %run-workflow-loop (workflow &key input agent-factory skill-registry event-log
                                      run-id cancellation-token approval-hook
                                      security-manager principal
                                      security-pipeline resume-state)
  (let* ((factory (%normalize-workflow-factory agent-factory))
         (approval (%workflow-normalize-approval-hook approval-hook))
         (steps (workflow-steps workflow))
         (start-index (if resume-state
                          (or (getf resume-state :next-step-index) 1)
                          1))
         (effective-input (if resume-state
                              (or (getf resume-state :input) "")
                              input))
         (prior-projected
           (if resume-state
               (remove-if
                (lambda (item)
                  (or (not (eq (getf item :status :ok) :ok))
                      (>= (getf item :index 1) start-index)))
                (getf resume-state :step-results))
               '()))
         (prior-results
           (mapcar (lambda (item)
                     (%workflow-step-result-from-projection workflow item))
                   prior-projected))
         (outputs (%workflow-state-outputs prior-projected))
         (previous (or (getf resume-state :final-output) ""))
         (structured-outputs
           (if resume-state
               (loop for result in prior-projected
                     when (eq (getf result :status :ok) :ok)
                       collect (cons (getf result :step-id)
                                     (getf result :structured-output)))
               '()))
         (results (copy-list prior-results))
         (index 0))
    (when resume-state
      (%workflow-append event-log
                        (list :action :run-resumed
                              :workflow-id (workflow-id workflow)
                              :run-id run-id
                              :next-step-index start-index)))
    (dolist (step steps)
      (incf index)
      (when (>= index start-index)
        (when (%workflow-cancelled-token-p cancellation-token)
          (let ((condition (%workflow-cancelled-condition cancellation-token)))
            (%workflow-append event-log
                              (list :action :run-finished
                                    :workflow-id (workflow-id workflow)
                                    :run-id run-id
                                    :status :cancelled
                                    :stop-reason :cancelled
                                    :next-step-index index
                                    :final-output previous
                                    :condition-text (format nil "~A" condition)))
            (return-from %run-workflow-loop
              (%workflow-make-run-result workflow run-id :cancelled results previous
                                         condition structured-outputs))))
        (let ((rendered nil))
          (handler-case
              (let* ((raw-prompt
                       (render-workflow-prompt (workflow-step-prompt step)
                                               :input effective-input
                                               :previous previous
                                               :outputs outputs))
                     (rendered-prompt
                       (%workflow-step-skill-prompt step raw-prompt skill-registry)))
                (setf rendered rendered-prompt)
                (let ((approval-denied-reason nil))
                  (when (or approval security-manager security-pipeline)
                    (let* ((request-metadata
                             (list :component :orchestration
                                   :workflow-id (workflow-id workflow)
                                   :run-id run-id
                                   :step-id (workflow-step-id step)
                                   :step-index index
                                   :correlation-id (format nil "workflow-~A-step-~A"
                                                           (workflow-id workflow)
                                                           index)))
                           (result
                             (%workflow-authorize-approval
                              security-manager principal approval
                              (if approval :ask :defer)
                              (lambda (security-approval-request)
                                (declare (ignore security-approval-request))
                                (list :workflow-id (workflow-id workflow)
                                      :run-id run-id
                                      :step-id (workflow-step-id step)
                                      :step-index index
                                      :prompt rendered-prompt
                                      :input effective-input))
                              :action :workflow-approval
                              :resource (workflow-step-id step)
                              :requires-approval-p (not (null approval))
                              :metadata request-metadata
                              :security-pipeline security-pipeline)))
                      (unless (security-decision-result-allowed-p result)
                        (setf approval-denied-reason
                              (or (security-decision-result-approval-reason result)
                                  (policy-decision-reason
                                   (security-decision-result-decision result))
                                  "Approval denied.")))))
                  (when approval-denied-reason
                    (let ((reason approval-denied-reason))
                      (let* ((condition
                               (make-condition 'workflow-approval-denied
                                               :step-id (workflow-step-id step)
                                               :reason reason))
                             (step-result
                               (make-instance 'workflow-step-result
                                              :step step
                                              :step-id (workflow-step-id step)
                                              :index index
                                              :prompt rendered-prompt
                                              :output nil
                                              :agent-run-result nil
                                              :status :denied
                                              :condition condition)))
                        (setf results (append results (list step-result)))
                        (%workflow-append event-log
                                          (list :action :step-started
                                                :run-id run-id
                                                :step-id (workflow-step-id step)
                                                :index index
                                                :prompt rendered-prompt))
                        (%workflow-append event-log
                                          (list :action :step-finished
                                                :run-id run-id
                                                :step-id (workflow-step-id step)
                                                :index index
                                                :prompt rendered-prompt
                                                :status :denied
                                                :next-step-index index
                                                :condition-text reason))
                        (%workflow-append event-log
                                          (list :action :run-finished
                                                :workflow-id (workflow-id workflow)
                                                :run-id run-id
                                                :status :approval-denied
                                                :stop-reason :approval-denied
                                                :next-step-index index
                                                :final-output previous
                                                :condition-text reason))
                        (return-from %run-workflow-loop
                          (%workflow-make-run-result
                           workflow run-id :approval-denied results previous
                           condition structured-outputs))))))
                (%workflow-append event-log
                                  (list :action :step-started
                                        :run-id run-id
                                        :step-id (workflow-step-id step)
                                        :index index
                                        :prompt rendered-prompt))
                (when (%workflow-cancelled-token-p cancellation-token)
                  (let ((condition (%workflow-cancelled-condition cancellation-token)))
                    (%workflow-append event-log
                                      (list :action :run-finished
                                            :workflow-id (workflow-id workflow)
                                            :run-id run-id
                                            :status :cancelled
                                            :stop-reason :cancelled
                                            :next-step-index index
                                            :final-output previous
                                            :condition-text (format nil "~A" condition)))
                    (return-from %run-workflow-loop
                      (%workflow-make-run-result workflow run-id :cancelled results
                                                 previous condition structured-outputs))))
                (let* ((agent (funcall factory step rendered-prompt)))
                  (unless (typep agent 'agent)
                    (error 'invalid-workflow-execution
                           :reason
                           (format nil "Agent factory for step ~S returned ~S, not an AGENT."
                                   (workflow-step-id step) agent)))
                  (conversation-append-message (agent-conversation agent)
                                               (make-user-message rendered-prompt))
                  (let* ((max-turns (or (workflow-step-max-turns step)
                                        (workflow-max-turns workflow)))
                         (run-result
                           (if cancellation-token
                               (if max-turns
                                   (run-agent agent :max-turns max-turns
                                              :cancellation-token cancellation-token)
                                   (run-agent agent :cancellation-token cancellation-token))
                               (if max-turns
                                   (run-agent agent :max-turns max-turns)
                                   (run-agent agent))))
                         (stop-reason (agent-run-result-stop-reason run-result)))
                    (unless (typep run-result 'agent-run-result)
                      (error 'invalid-workflow-execution
                             :reason
                             (format nil "RUN-AGENT for step ~S returned ~S, not an AGENT-RUN-RESULT."
                                     (workflow-step-id step) run-result)))
                    (when (or (eq stop-reason :cancelled)
                              (%workflow-cancelled-token-p cancellation-token))
                      (let ((condition (%workflow-cancelled-condition cancellation-token)))
                        (setf results
                              (append results
                                      (list (make-instance 'workflow-step-result
                                                           :step step
                                                           :step-id (workflow-step-id step)
                                                           :index index
                                                           :prompt rendered-prompt
                                                           :output nil
                                                           :agent-run-result run-result
                                                           :status :cancelled
                                                           :condition condition))))
                        (%workflow-append event-log
                                          (list :action :step-finished
                                                :run-id run-id
                                                :step-id (workflow-step-id step)
                                                :index index
                                                :prompt rendered-prompt
                                                :status :cancelled
                                                :next-step-index index
                                                :condition-text (format nil "~A" condition)))
                        (%workflow-append event-log
                                          (list :action :run-finished
                                                :workflow-id (workflow-id workflow)
                                                :run-id run-id
                                                :status :cancelled
                                                :stop-reason :cancelled
                                                :next-step-index index
                                                :final-output previous
                                                :condition-text (format nil "~A" condition)))
                        (return-from %run-workflow-loop
                          (%workflow-make-run-result workflow run-id :cancelled results
                                                     previous condition structured-outputs))))
                    (let* ((final-message (agent-run-result-final-message run-result))
                           (output (if final-message (message-content final-message) ""))
                           (parser (workflow-step-output-parser step))
                           (structured-output
                             (when parser (funcall parser step output))))
                      (%workflow-append
                       event-log
                       (list :action :step-finished
                             :run-id run-id
                             :step-id (workflow-step-id step)
                             :index index
                             :prompt rendered-prompt
                             :output output
                             :structured-output structured-output
                             :status :ok
                             :next-step-index (1+ index)))
                      (setf previous output)
                      (setf outputs (append outputs
                                            (list (cons (workflow-step-id step) output))))
                      (setf structured-outputs
                            (append structured-outputs
                                    (list (cons (workflow-step-id step)
                                                structured-output))))
                      (setf results
                            (append results
                                    (list (make-instance 'workflow-step-result
                                                         :step step
                                                         :step-id (workflow-step-id step)
                                                         :index index
                                                         :prompt rendered-prompt
                                                         :output output
                                                         :agent-run-result run-result
                                                         :status :ok
                                                         :condition nil
                                                         :structured-output structured-output))))))))
            (agent-cancelled (condition)
              (declare (ignore condition))
              (let ((cancelled (%workflow-cancelled-condition cancellation-token)))
                (setf results
                      (append results
                              (list (make-instance 'workflow-step-result
                                                   :step step
                                                   :step-id (workflow-step-id step)
                                                   :index index
                                                   :prompt rendered
                                                   :output nil
                                                   :agent-run-result nil
                                                   :status :cancelled
                                                   :condition cancelled))))
                (%workflow-append event-log
                                  (list :action :step-finished
                                        :run-id run-id
                                        :step-id (workflow-step-id step)
                                        :index index
                                        :prompt rendered
                                        :status :cancelled
                                        :next-step-index index
                                        :condition-text (format nil "~A" cancelled)))
                (%workflow-append event-log
                                  (list :action :run-finished
                                        :workflow-id (workflow-id workflow)
                                        :run-id run-id
                                        :status :cancelled
                                        :stop-reason :cancelled
                                        :next-step-index index
                                        :final-output previous
                                        :condition-text (format nil "~A" cancelled)))
                (return-from %run-workflow-loop
                  (%workflow-make-run-result workflow run-id :cancelled results
                                             previous cancelled structured-outputs))))
            (error (condition)
              (setf results
                    (append results
                            (list (make-instance 'workflow-step-result
                                                 :step step
                                                 :step-id (workflow-step-id step)
                                                 :index index
                                                 :prompt rendered
                                                 :output nil
                                                 :agent-run-result nil
                                                 :status :error
                                                 :condition condition))))
              (%workflow-append event-log
                                (list :action :step-finished
                                      :run-id run-id
                                      :step-id (workflow-step-id step)
                                      :index index
                                      :prompt rendered
                                      :status :error
                                      :next-step-index index
                                      :condition-text (format nil "~A" condition)))
              (%workflow-append event-log
                                (list :action :run-finished
                                      :workflow-id (workflow-id workflow)
                                      :run-id run-id
                                      :status :error
                                      :stop-reason :error
                                      :next-step-index index
                                      :final-output previous
                                      :condition-text (format nil "~A" condition)))
              (return-from %run-workflow-loop
                (%workflow-make-run-result workflow run-id :error results previous
                                           condition structured-outputs)))))))
    (%workflow-append event-log
                      (list :action :run-finished
                            :workflow-id (workflow-id workflow)
                            :run-id run-id
                            :status :completed
                            :stop-reason :completed
                            :next-step-index (1+ (length steps))
                            :final-output previous))
    (%workflow-make-run-result workflow run-id :completed results previous nil
                               structured-outputs)))

(defun %next-workflow-run-id (workflow event-log)
  (if event-log
      (let* ((runs (project-workflow-runs event-log))
             (count (count (workflow-id workflow) runs
                           :key (lambda (state) (getf state :workflow-id))
                           :test #'eq)))
        (format nil "~A-run-~D" (workflow-id workflow) (1+ count)))
      (format nil "~A-run-1" (workflow-id workflow))))

(defun run-workflow (workflow &key (input "") agent-factory skill-registry
                             event-log run-id cancellation-token approval-hook
                             security-manager security-pipeline principal)
  "Execute WORKFLOW sequentially and return a WORKFLOW-RUN-RESULT.

AGENT-FACTORY is called as (funcall agent-factory step prompt) and must return
a fresh AGENT. Step prompts support {{input}}, {{previous}}, and {{step:ID}}.
Optional EVENT-LOG (SESSION-LOG or SESSION-HANDLE) records durable workflow
run/step extension events. CANCELLATION-TOKEN cooperatively stops execution;
APPROVAL-HOOK is called before each step with a context plist and may deny by
returning NIL or (VALUES NIL reason). Step OUTPUT-PARSER functions produce
structured outputs persisted in results/events."
  (check-type workflow workflow)
  (unless (stringp input)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow input must be a string, got ~S." input)))
  (when skill-registry
    (unless (typep skill-registry 'skill-registry)
      (error 'invalid-workflow-execution
             :reason (format nil "Skill registry must be NIL or a SKILL-REGISTRY, got ~S."
                             skill-registry))))
  (when (and event-log
             (not (or (typep event-log 'session-log)
                      (typep event-log 'session-handle))))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow event log must be NIL, a SESSION-LOG, or a SESSION-HANDLE, got ~S."
                           event-log)))
  (when (and run-id (not (and (stringp run-id) (plusp (length run-id)))))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow run id must be NIL or a non-empty string, got ~S."
                           run-id)))
  (when (and cancellation-token (not (typep cancellation-token 'cancellation-token)))
    (error 'invalid-workflow-execution
           :reason (format nil "Cancellation token must be NIL or a CANCELLATION-TOKEN, got ~S."
                           cancellation-token)))
  (let ((effective-run-id (or run-id (%next-workflow-run-id workflow event-log))))
    (when event-log
      (%workflow-append event-log
                        (list :action :run-started
                              :workflow-id (workflow-id workflow)
                              :run-id effective-run-id
                              :input input
                              :status :running
                              :next-step-index 1)))
    (%run-workflow-loop workflow
                        :input input
                        :agent-factory agent-factory
                        :skill-registry skill-registry
                        :event-log event-log
                        :run-id effective-run-id
                        :cancellation-token cancellation-token
                        :approval-hook approval-hook
                        :security-manager security-manager
                        :security-pipeline security-pipeline
                        :principal principal
                        :resume-state nil)))

(defun resume-workflow (workflow &key run-id event-log agent-factory skill-registry
                                     cancellation-token approval-hook
                                     security-manager security-pipeline principal)
  "Resume an incomplete durable workflow run from its projected next step.

EVENT-LOG and RUN-ID are required. Prior completed steps are included in the
returned result and their outputs/structured outputs feed remaining prompts.
Cancelled, approval-denied, error, or interrupted running runs can be resumed."
  (check-type workflow workflow)
  (unless event-log
    (error 'invalid-workflow-execution :reason "RESUME-WORKFLOW requires :EVENT-LOG."))
  (unless (and (stringp run-id) (plusp (length run-id)))
    (error 'invalid-workflow-execution
           :reason (format nil "RESUME-WORKFLOW requires a non-empty :RUN-ID, got ~S."
                           run-id)))
  (when (and cancellation-token (not (typep cancellation-token 'cancellation-token)))
    (error 'invalid-workflow-execution
           :reason (format nil "Cancellation token must be NIL or a CANCELLATION-TOKEN, got ~S."
                           cancellation-token)))
  (let ((state (project-workflow-run event-log run-id)))
    (unless state
      (error 'invalid-workflow-execution
             :reason (format nil "Cannot resume unknown workflow run ~S." run-id)))
    (unless (eq (getf state :workflow-id) (workflow-id workflow))
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow run ~S belongs to ~S, not ~S."
                             run-id (getf state :workflow-id) (workflow-id workflow))))
    (when (eq (getf state :status) :completed)
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow run ~S is already completed." run-id)))
    (%run-workflow-loop workflow
                        :input (getf state :input "")
                        :agent-factory agent-factory
                        :skill-registry skill-registry
                        :event-log event-log
                        :run-id run-id
                        :cancellation-token cancellation-token
                        :approval-hook approval-hook
                        :security-manager security-manager
                        :security-pipeline security-pipeline
                        :principal principal
                        :resume-state state)))
