(in-package #:ailh-agent-lifecycle)

;;; Portable message data

(defun %tool-call-data (tool-call)
  (check-type tool-call tool-call)
  (list :id (tool-call-id tool-call)
        :name (tool-call-name tool-call)
        :arguments (%copy-data (tool-call-arguments tool-call))))

(defun %tool-call-from-data (data)
  (unless (%proper-plist-p data)
    (error 'agent-lifecycle-recovery-error
           :reason "Stored tool call data must be a property list."))
  (make-tool-call :id (getf data :id)
                  :name (getf data :name)
                  :arguments (getf data :arguments)))

(defun agent-lifecycle-messages-data (messages)
  "Convert MESSAGES into a portable list of message plists."
  (mapcar (lambda (message)
            (check-type message message)
            (list :role (message-role message)
                  :content (message-content message)
                  :tool-calls (mapcar #'%tool-call-data
                                      (message-tool-calls message))
                  :tool-call-id (message-tool-call-id message)
                  :tool-name (message-tool-name message)))
          messages))

(defun agent-lifecycle-messages-from-data (data)
  "Convert portable message plists DATA into MESSAGE instances."
  (unless (listp data)
    (error 'agent-lifecycle-recovery-error
           :reason "Stored message data must be a list."))
  (mapcar (lambda (entry)
            (unless (%proper-plist-p entry)
              (error 'agent-lifecycle-recovery-error
                     :reason "Stored message entry must be a property list."))
            (make-message
             (getf entry :role)
             (or (getf entry :content) "")
             :tool-calls (mapcar #'%tool-call-from-data
                                 (getf entry :tool-calls))
             :tool-call-id (getf entry :tool-call-id)
             :tool-name (getf entry :tool-name)))
          data))

(defun agent-run-result-data (result)
  "Return a safe portable plist summary of AGENT-RUN-RESULT RESULT."
  (when result
    (list :stop-reason (agent-run-result-stop-reason result)
          :turns (agent-run-result-turns result)
          :final-message
          (let ((message (agent-run-result-final-message result)))
            (and (typep message 'message)
                 (list :role (message-role message)
                       :content (message-content message)))))))

(defun agent-run-paused-p (run)
  "Return true when RUN is paused."
  (check-type run agent-run)
  (eq (agent-run-status run) :paused))

(defun agent-run-completed-p (run)
  "Return true when RUN has completed."
  (check-type run agent-run)
  (eq (agent-run-status run) :completed))

(defun agent-lifecycle-build-resume-log (messages)
  "Build a fresh session log seeded with MESSAGE instances MESSAGES."
  (let ((log (make-session-log)))
    (dolist (message messages)
      (session-log-append log
                          (make-message-event :message message :delivery :normal)))
    log))

(defun %agent-run-pause-check (run)
  (lambda (info)
    (declare (ignore info))
    (when (agent-run-pause-requested-p run)
      (or (agent-run-pause-reason run) "Pause requested."))))

(defun %run-conversation-messages (runtime)
  (when (typep runtime 'agent)
    (let ((conversation (agent-conversation runtime)))
      (when conversation
        (conversation-messages conversation)))))

(defun %run-event-position (runtime)
  (if (typep runtime 'agent)
      (session-log-length (agent-event-log runtime))
      0))

(defun %run-checkpoint-payload (run agent &key extra)
  (append
   (list :run-id (agent-run-id run)
         :agent-id (agent-run-agent-id run)
         :definition-id (agent-run-definition-id run)
         :definition-version (agent-run-definition-version run)
         :status (agent-run-status run)
         :next-turn (agent-run-next-turn run)
         :remaining-turns (agent-run-remaining-turns run)
         :messages (agent-lifecycle-messages-data
                    (or (%run-conversation-messages agent) '())))
   extra))

(defun %make-checkpoint-function (manager run agent-holder)
  (lambda (info)
    (when (and agent-holder (car agent-holder))
      (checkpoint-agent-run
       manager run
       :reason (or (getf info :reason) :boundary)
       :payload (%run-checkpoint-payload
                 run (car agent-holder)
                 :extra (list :checkpoint-info (%copy-data info)))))))

(defun agent-lifecycle-build-agent (manager instance run
                                  &key prompt event-log messages
                                    provider-id model system-prompt max-turns hooks
                                    pause-check checkpoint-function)
  "Build the default runtime for INSTANCE and RUN.

Uses MANAGER's :AGENT-LOOP service when installed, otherwise builds through
the default AGENT-LOOP path. MANAGER's explicit tool registry and executor are
passed to the constructed runtime."
  (let* ((instance-scope (ensure-agent-instance-scope instance))
         (instance-context (or (agent-instance-runtime-context instance)
                               (make-context)))
         (definition (agent-instance-definition instance))
         (model-policy (agent-definition-model-policy definition))
         (effective-system-prompt
           (or system-prompt
               (agent-definition-instructions definition)))
         (effective-provider (or provider-id (getf model-policy :provider-id)))
         (effective-model (or model (getf model-policy :model)))
         (seed-messages
           (cond
             (messages messages)
             (prompt (list (make-message :user prompt)))
             (t '())))
         (has-system (find-if (lambda (message)
                                (eq (message-role message) :system))
                              seed-messages))
         (conversation
           (if (and effective-system-prompt (not has-system))
               (make-conversation
                :messages (cons (make-message :system effective-system-prompt)
                                seed-messages))
               (make-conversation :messages seed-messages)))
         (log (or event-log
                  (agent-lifecycle-build-resume-log
                   (conversation-messages conversation)))))
    (unless effective-provider
      (error 'invalid-agent-definition
             :reason "Default agent builder requires a provider id in the call or definition model policy."))
    (let ((arguments
            (append
             (list :context instance-context
                   :scope instance-scope
                   :provider-id effective-provider
                   :model effective-model
                   :conversation conversation
                   :tool-registry (and manager
                                      (agent-manager-tool-registry manager))
                   :tool-executor (and manager
                                      (agent-manager-tool-executor manager))
                   :event-log log
                   :max-turns (or max-turns
                                  (max 1 (agent-run-remaining-turns run)))
                   :pause-check pause-check
                   :checkpoint-function checkpoint-function)
             (when hooks (list :hooks hooks))))
          (loop (and manager (agent-manager-agent-loop manager))))
      (if loop
          (apply #'agent-loop-build-runtime loop arguments)
          (apply #'make-agent arguments)))))

(defun %build-run-agent (manager instance run
                         &key prompt event-log messages provider-id model
                           system-prompt max-turns hooks)
  (let* ((instance-scope (ensure-agent-instance-scope instance))
         (instance-context (or (agent-instance-runtime-context instance)
                               (make-context)))
         (agent-holder (list nil))
         (pause-check (%agent-run-pause-check run))
         (checkpoint-function (%make-checkpoint-function manager run agent-holder))
         (builder (agent-manager-agent-builder manager))
         (loop (agent-manager-agent-loop manager))
         (agent
           (if builder
               (funcall builder
                        (list :manager manager
                              :instance instance
                              :run run
                              :scope instance-scope
                              :context instance-context
                              :definition (agent-instance-definition instance)
                              :prompt prompt
                              :event-log event-log
                              :messages messages
                              :provider-id provider-id
                              :model model
                              :system-prompt system-prompt
                              :max-turns (or max-turns
                                             (max 1 (agent-run-remaining-turns run)))
                              :hooks hooks
                              :pause-check pause-check
                              :checkpoint-function checkpoint-function
                              :agent-loop loop))
               (agent-lifecycle-build-agent
                manager instance run
                :prompt prompt :event-log event-log :messages messages
                :provider-id provider-id :model model
                :system-prompt system-prompt :max-turns max-turns
                :hooks hooks :pause-check pause-check
                :checkpoint-function checkpoint-function))))
    (unless (or (typep agent 'agent)
                (and loop (not (typep loop 'default-agent-loop))))
      (error 'invalid-agent-definition
             :reason (format nil "Agent builder returned ~S, not an AGENT." agent)))
    (when (typep agent 'agent)
      (agent-set-pause-check agent pause-check))
    (setf (car agent-holder) agent)
    agent))

(defun %finish-instance-run (instance)
  (cond
    ((eq (agent-instance-state instance) :running)
     (transition-agent instance :stopping :reason "run-finished")
     (transition-agent instance :stopped :reason "run-finished"))
    ((eq (agent-instance-state instance) :paused)
     (transition-agent instance :stopping :reason "run-cancelled")
     (transition-agent instance :stopped :reason "run-cancelled"))
    ((eq (agent-instance-state instance) :ready)
     (transition-agent instance :stopping :reason "run-finished")
     (transition-agent instance :stopped :reason "run-finished"))))

(defun %pause-instance (instance)
  (when (eq (agent-instance-state instance) :running)
    (transition-agent instance :pausing :reason "agent run paused")
    (transition-agent instance :paused :reason "agent run paused"))
  (when (eq (agent-instance-state instance) :ready)
    (transition-agent instance :pausing :reason "agent run paused")
    (transition-agent instance :paused :reason "agent run paused")))

(defun %apply-run-result (manager run instance agent result)
  (let* ((stop-reason (and result (agent-run-result-stop-reason result)))
         (turns (agent-run-result-turns result))
         (next-turn (+ (agent-run-next-turn run) (max 0 (or turns 0)))))
    (setf (agent-run-last-result run) result
          (agent-run-last-stop-reason run) stop-reason
          (agent-run-next-turn run) next-turn
          (agent-run-remaining-turns run)
          (max 0 (- (agent-run-remaining-turns run) (max 0 (or turns 0)))))
    (cond
      ((eq stop-reason :paused)
       (transition-agent-run run :paused :reason (or (agent-run-pause-reason run)
                                                     "Pause requested."))
       (%pause-instance instance)
       (let ((payload (%run-checkpoint-payload
                       run agent
                       :extra (list :event-position
                                    (%run-event-position agent)))))
         (checkpoint-agent-run manager run :reason :pause :payload payload))
       (%persist-agent-run manager run)
       (%persist-entity manager :agent-instance (agent-instance-id instance)
                        (agent-instance-data instance))
       (%manager-append-event manager :agent-run (agent-run-id run)
                              :run-paused
                              (list :run-id (agent-run-id run)
                                    :next-turn next-turn
                                    :checkpoint-id (agent-run-checkpoint-id run))))
      ((member stop-reason '(:completed :max-turns) :test #'eq)
       (transition-agent-run run :completed :reason stop-reason)
       (%finish-instance-run instance)
       (setf (agent-run-ended-at run) (persistence-now))
       (let ((payload (%run-checkpoint-payload
                       run agent
                       :extra (list :event-position
                                    (%run-event-position agent)))))
         (checkpoint-agent-run manager run :reason :completion :payload payload))
       (%persist-agent-run manager run)
       (%persist-entity manager :agent-instance (agent-instance-id instance)
                        (agent-instance-data instance))
       (%manager-append-event manager :agent-run (agent-run-id run)
                              :run-completed
                              (list :run-id (agent-run-id run)
                                    :stop-reason stop-reason
                                    :checkpoint-id (agent-run-checkpoint-id run))))
      ((eq stop-reason :cancelled)
       (transition-agent-run run :cancelled :reason :cancelled)
       (%finish-instance-run instance)
       (setf (agent-run-ended-at run) (persistence-now))
       (checkpoint-agent-run manager run :reason :cancelled
                             :payload (%run-checkpoint-payload run agent))
       (%persist-agent-run manager run)
       (%persist-entity manager :agent-instance (agent-instance-id instance)
                        (agent-instance-data instance))
       (%manager-append-event manager :agent-run (agent-run-id run)
                              :run-cancelled
                              (list :run-id (agent-run-id run))))
      (t
       (transition-agent-run run :completed :reason :completed)
       (%finish-instance-run instance)
       (setf (agent-run-ended-at run) (persistence-now))
       (%persist-agent-run manager run)
       (%manager-append-event manager :agent-run (agent-run-id run)
                              :run-completed
                              (list :run-id (agent-run-id run))))))
  run)

(defun %execute-agent-run (manager run instance definition
                           &key prompt event-log messages provider-id model
                             system-prompt max-turns hooks middleware)
  (flet ((execute-core ()
           (let ((agent nil))
             (handler-case
                 (progn
                   (setf agent
                         (%build-run-agent
                          manager instance run
                          :prompt prompt :event-log event-log :messages messages
                          :provider-id provider-id :model model
                          :system-prompt system-prompt
                          :max-turns (or max-turns (max 1 (agent-run-remaining-turns run)))
                          :hooks hooks))
                   (let* ((loop (agent-manager-agent-loop manager))
                          (result
                            (if loop
                                (agent-loop-run
                                 loop agent
                                 :max-turns (or max-turns
                                                (max 1 (agent-run-remaining-turns run)))
                                 :initial-turn (agent-run-next-turn run)
                                 :hooks hooks)
                                (run-agent
                                 agent
                                 :max-turns (or max-turns
                                                (max 1 (agent-run-remaining-turns run)))
                                 :initial-turn (agent-run-next-turn run)
                                 :hooks hooks))))
                     (%apply-run-result manager run instance agent result)))
               (agent-paused (condition)
                 (declare (ignore condition))
                 (let ((result (make-instance 'agent-run-result
                                              :stop-reason :paused
                                              :turns 0)))
                   (%apply-run-result manager run instance agent result)))
               (error (condition)
                 (setf (agent-run-last-error run) (princ-to-string condition))
                 (handler-case
                     (transition-agent-run run :failed :reason condition)
                   (error () (setf (agent-run-status run) :failed)))
                 (setf (agent-run-ended-at run) (persistence-now))
                 (when (and instance (eq (agent-instance-state instance) :running))
                   (handler-case (transition-agent instance :failed :reason condition)
                     (error () nil)))
                 (%persist-agent-run manager run)
                 (when instance
                   (%persist-entity manager :agent-instance
                                    (agent-instance-id instance)
                                    (agent-instance-data instance)))
                 (%manager-append-event manager :agent-run (agent-run-id run)
                                        :run-failed
                                        (list :run-id (agent-run-id run)
                                              :error (princ-to-string condition)))
                 (error condition))))))
    (let* ((combined (append (agent-manager-middleware manager)
                             (normalize-middleware-list middleware)))
           (context (list :phase (agent-run-status run)
                          :run-id (agent-run-id run)
                          :agent-id (agent-run-agent-id run)
                          :instance-id (agent-instance-id instance)
                          :definition-id (agent-definition-id definition))))
      (run-with-agent-scheduler
       (agent-manager-scheduler manager)
       (agent-run-id run)
       (lambda ()
         (run-agent-middleware-chain combined context #'execute-core))))))

(defun normalize-middleware-list (middleware)
  (mapcar #'normalize-agent-middleware middleware))

(defun run-agent-run (manager run &key prompt event-log provider-id model
                                         system-prompt max-turns hooks middleware)
  "Execute queued AGENT-RUN RUN through MANAGER and return RUN."
  (check-type manager agent-manager)
  (check-type run agent-run)
  (let* ((instance (find-agent-instance (agent-manager-registry manager)
                                        (agent-run-agent-id run)))
         (definition (find-managed-agent-definition
                      manager (agent-run-definition-id run)
                      :version (agent-run-definition-version run))))
    (unless instance
      (error 'unknown-agent-instance :id (agent-run-agent-id run)))
    (unless definition
      (error 'unknown-agent-definition
             :id (agent-run-definition-id run)
             :version (agent-run-definition-version run)))
    (transition-agent-run run :running :reason :started)
    (transition-agent instance :running :reason (agent-run-id run))
    (setf (agent-run-started-at run) (or (agent-run-started-at run)
                                         (persistence-now)))
    (%persist-agent-run manager run)
    (%persist-entity manager :agent-instance (agent-instance-id instance)
                     (agent-instance-data instance))
    (%manager-append-event manager :agent-run (agent-run-id run)
                           :run-started
                           (list :run-id (agent-run-id run)
                                 :agent-id (agent-run-agent-id run)
                                 :definition-id (agent-run-definition-id run)
                                 :definition-version
                                 (agent-run-definition-version run)))
    (%execute-agent-run manager run instance definition
                        :prompt prompt :event-log event-log
                        :provider-id provider-id :model model
                        :system-prompt system-prompt :max-turns max-turns
                        :hooks hooks :middleware middleware)
    run))

(defun pause-agent-run (manager run &key reason)
  "Request a cooperative pause, or pause a queued run immediately."
  (check-type manager agent-manager)
  (check-type run agent-run)
  (let ((instance (find-agent-instance (agent-manager-registry manager)
                                       (agent-run-agent-id run))))
    (unless instance
      (error 'unknown-agent-instance :id (agent-run-agent-id run)))
    (cond
      ((eq (agent-run-status run) :running)
       (setf (agent-run-pause-requested-p run) t
             (agent-run-pause-reason run) (or reason "Pause requested."))
       (%persist-agent-run manager run)
       (%manager-append-event manager :agent-run (agent-run-id run)
                              :run-pause-requested
                              (list :run-id (agent-run-id run)
                                    :reason (agent-run-pause-reason run)))
       run)
      ((eq (agent-run-status run) :queued)
       (setf (agent-run-pause-requested-p run) t
             (agent-run-pause-reason run) (or reason "Pause requested."))
       (transition-agent-run run :paused :reason (agent-run-pause-reason run))
       (%pause-instance instance)
       (checkpoint-agent-run manager run :reason :pause
                             :payload (%run-checkpoint-payload run nil))
       (%persist-agent-run manager run)
       (%persist-entity manager :agent-instance (agent-instance-id instance)
                        (agent-instance-data instance))
       (%manager-append-event manager :agent-run (agent-run-id run)
                              :run-paused
                              (list :run-id (agent-run-id run)
                                    :checkpoint-id (agent-run-checkpoint-id run)))
       run)
      ((eq (agent-run-status run) :paused)
       run)
      (t
       (error 'invalid-agent-run-transition
              :run-id (agent-run-id run)
              :from (agent-run-status run)
              :to :paused)))))

(defun resume-agent-run (manager run &key event-log max-turns hooks middleware)
  "Resume a paused RUN from its latest checkpoint and return RUN."
  (check-type manager agent-manager)
  (check-type run agent-run)
  (unless (eq (agent-run-status run) :paused)
    (error 'invalid-agent-run-transition
           :run-id (agent-run-id run)
           :from (agent-run-status run)
           :to :running))
  (let* ((instance (find-agent-instance (agent-manager-registry manager)
                                        (agent-run-agent-id run)))
         (definition (find-managed-agent-definition
                      manager (agent-run-definition-id run)
                      :version (agent-run-definition-version run)))
         (checkpoint
           (or (and (agent-run-checkpoint-id run)
                    (handler-case
                        (let ((candidate
                                (load-checkpoint
                                 (agent-manager-checkpoint-store manager)
                                 (agent-run-checkpoint-id run))))
                          (and (%valid-checkpoint-for-run-p manager candidate)
                               candidate))
                      (error () nil)))
               (%select-checkpoint-for-run manager (agent-run-id run)))))
    (unless instance
      (error 'unknown-agent-instance :id (agent-run-agent-id run)))
    (unless definition
      (error 'unknown-agent-definition
             :id (agent-run-definition-id run)
             :version (agent-run-definition-version run)))
    (unless checkpoint
      (error 'agent-lifecycle-recovery-error
             :reason (format nil "No valid checkpoint found to resume run ~S."
                             (agent-run-id run))))
    (let* ((payload (checkpoint-payload checkpoint))
           (messages (agent-lifecycle-messages-from-data
                      (or (getf payload :messages) '())))
           (next-turn (or (getf payload :next-turn)
                          (agent-run-next-turn run)))
           (remaining (or (getf payload :remaining-turns)
                          (agent-run-remaining-turns run)))
           (log (or event-log
                    (agent-lifecycle-build-resume-log messages))))
      (setf (agent-run-checkpoint-id run) (checkpoint-id checkpoint)
            (agent-run-next-turn run) next-turn
            (agent-run-remaining-turns run) remaining
            (agent-run-pause-requested-p run) nil
            (agent-run-pause-reason run) nil)
      (transition-agent-run run :running :reason :resumed)
      (transition-agent instance :running :reason (agent-run-id run))
      (setf (agent-run-started-at run) (or (agent-run-started-at run)
                                           (persistence-now)))
      (%persist-agent-run manager run)
      (%persist-entity manager :agent-instance (agent-instance-id instance)
                       (agent-instance-data instance))
      (%manager-append-event manager :agent-run (agent-run-id run)
                             :run-resumed
                             (list :run-id (agent-run-id run)
                                   :checkpoint-id (checkpoint-id checkpoint)
                                   :next-turn next-turn))
      (%execute-agent-run manager run instance definition
                          :event-log log :messages messages
                          :max-turns (or max-turns
                                         (max 1 (agent-run-remaining-turns run)))
                          :hooks hooks :middleware middleware)
      run)))
