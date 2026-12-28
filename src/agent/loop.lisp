(in-package #:ailh-agent-runtime)

(defun %signal-if-pause-requested (state)
  (let* ((agent (agent-run-state-agent state))
         (check (agent-pause-check agent)))
    (when check
      (let ((reason (funcall check (%run-state-hook-info state))))
        (when reason
          (let ((text (if (stringp reason)
                          reason
                          "Agent run paused.")))
            (%call-agent-checkpoint state :pause :reason text)
            (error (make-condition 'agent-paused :reason text))))))))

(defun %drain-steer-messages (state turn)
  (let* ((agent (agent-run-state-agent state))
         (messages (agent-inbox-drain (agent-inbox agent) :steer)))
    (dolist (message messages)
      (%append-state-event
       state
       (make-message-event :message message :delivery :steer :turn turn)))
    messages))

(defun %drain-followup-messages (state turn)
  (let* ((agent (agent-run-state-agent state))
         (messages (agent-inbox-drain (agent-inbox agent) :followup)))
    (dolist (message messages)
      (%append-state-event
       state
       (make-message-event :message message :delivery :followup
                           :turn (1+ turn))))
    messages))

(defun %run-turn-body (state turn)
  (let* ((agent (agent-run-state-agent state))
         (inbox (agent-inbox agent))
         (turn-ended-p nil))
    (%transition-run-state state :turn-start :turn turn :kind nil)
    (setf (agent-run-state-current-step state) 0
          (agent-run-state-current-kind state) nil)
    (%append-state-event state (make-turn-start-event :turn turn))
    (flet ((end-turn (status stop-reason condition)
             (unless turn-ended-p
               (setf turn-ended-p t)
               (%append-state-event
                state
                (make-turn-end-event :turn turn :status status
                                     :stop-reason stop-reason
                                     :condition condition))
               (agent-runtime-observe-lifecycle
                agent :turn-stopping
                (%run-state-hook-info
                 state
                 :stop-reason stop-reason
                 :condition condition
                 :final-message (agent-run-state-last-assistant-message state))
                :state state)
               (%transition-run-state
                state :turn-end
                :stop-reason stop-reason
                :condition condition))))
      (handler-case
          (progn
            (%drain-steer-messages state turn)
            (let* ((response (%run-model-step state))
                   (message (completion-response-message response))
                   (tool-calls (message-tool-calls message)))
              (setf (agent-run-state-last-response state) response
                    (agent-run-state-last-assistant-message state) message)
              (incf (agent-run-state-turns state))
              (cond
                (tool-calls
                 (%run-tool-calls state tool-calls)
                 (if (>= turn (agent-run-state-turn-limit state))
                     (progn
                       (end-turn :ok :max-turns nil)
                       (%transition-run-state state :max-turns
                                              :stop-reason :max-turns)
                       :max-turns)
                     (progn
                       (end-turn :ok :continue nil)
                       :continue)))
                ((and (< turn (agent-run-state-max-turns state))
                      (plusp (agent-inbox-pending-count inbox :followup)))
                 (end-turn :ok :completed nil)
                 (%drain-followup-messages state turn)
                 :continue)
                (t
                 (end-turn :ok :completed nil)
                 (%transition-run-state state :completed
                                        :stop-reason :completed)
                 :completed))))
        (agent-cancelled (condition)
          (end-turn :cancelled :cancelled condition)
          (%transition-run-state state :cancelled
                                 :stop-reason :cancelled
                                 :condition condition)
          :cancelled)
        (error (condition)
          (end-turn :error :error condition)
          (%transition-run-state state :error
                                 :stop-reason :error
                                 :condition condition)
          (error condition))))))

(defun %run-turn (state turn)
  (call-with-telemetry-span
   "agent.turn" :agent
   (lambda ()
     (prog1 (%run-turn-body state turn)
       (%agent-record-metric state "agent.turns" :counter 1
                             (list :agent.turn turn))))
   :attributes (%agent-telemetry-attributes state :agent.turn turn)))

(defun make-agent-run-result (state)
  (make-instance 'agent-run-result
                 :final-message (agent-run-state-last-assistant-message state)
                 :stop-reason (agent-run-state-stop-reason state)
                 :turns (agent-run-state-turns state)
                 :last-response (agent-run-state-last-response state)))

(defun %run-agent-loop (state)
  (let* ((turn-limit (agent-run-state-turn-limit state))
         (initial-turn (1+ (- turn-limit
                              (agent-run-state-max-turns state)))))
    (handler-case
        (loop for turn from initial-turn to turn-limit
              do (%signal-if-cancelled state)
                 (%signal-if-pause-requested state)
                 (let ((outcome (%run-turn state turn)))
                   (cond
                     ((eq outcome :continue) nil)
                     ((eq outcome :completed)
                      (return (make-agent-run-result state)))
                     ((eq outcome :max-turns)
                      (return (make-agent-run-result state)))
                     ((eq outcome :cancelled)
                      (return (make-agent-run-result state)))
                     (t
                      (error 'invalid-agent-configuration
                             :reason (format nil "Unknown turn outcome ~S." outcome))))))
      (agent-cancelled (condition)
        (%transition-run-state state :cancelled
                               :stop-reason :cancelled
                               :condition condition)
        (make-agent-run-result state))
      (agent-paused (condition)
        (%transition-run-state state :paused
                               :stop-reason :paused
                               :condition condition)
        (make-agent-run-result state))
      (error (condition)
        (%transition-run-state state :error
                               :stop-reason :error
                               :condition condition)
        (error condition)))))

(defun run-agent (agent &key max-turns hooks cancellation-token
                               (initial-turn 1))
  "Run AGENT through the explicit event-sourced turn/step state machine.

Each turn logs a TURN-START-EVENT, drains queued steer messages, runs one
model step (with per-step tool-schema snapshot and durable retry/attempt
events), executes requested tool steps through the guarded executor with
permission/approval/intent events, and logs a TURN-END-EVENT. Injected
messages are logged immediately; steer messages are delivered at the next model
step; followup messages are delivered after a turn completes when budget
remains. Cancellation tokens and interrupt events stop the run cooperatively.
HOOKS and CANCELLATION-TOKEN override the agent's configured values for this
run.

The event log is the source of truth for conversation messages and trace steps.
Provider failures are re-signaled after durable attempt and step error events
are recorded; tool failures become error observations so the model can
continue."
  (check-type agent agent)
  (when (agent-disposed-p agent)
    (error 'agent-disposed))
  (when (and max-turns (not (and (integerp max-turns) (plusp max-turns))))
    (error 'invalid-agent-configuration
           :reason (format nil "Max turns must be NIL or a positive integer, got ~S."
                           max-turns)))
  (unless (and (integerp initial-turn) (plusp initial-turn))
    (error 'invalid-agent-configuration
           :reason (format nil "Initial turn must be a positive integer, got ~S."
                           initial-turn)))
  (when hooks
    (check-type hooks agent-hook-set))
  (when cancellation-token
    (check-type cancellation-token cancellation-token))
  (when (%agent-running-p agent)
    (error 'agent-already-running))
  (let* ((effective-max-turns (or max-turns (agent-max-turns agent)))
         (effective-hooks (or hooks (agent-hooks agent)))
         (effective-token (or cancellation-token
                              (agent-cancellation-token agent)))
         (state (make-agent-run-state :agent agent
                                      :max-turns effective-max-turns
                                      :initial-turn initial-turn
                                      :hooks effective-hooks
                                      :cancellation-token effective-token)))
    (setf (slot-value agent 'cancellation-token) effective-token
          (agent-last-run-state agent) state)
    (setf (%agent-running-p agent) t)
    (let* ((base (or (current-telemetry-context)
                     (make-telemetry-context)))
           (run-id (make-span-id (list :agent-run (platform-now))))
           (agent-id (or (telemetry-context-agent-id base)
                         (format nil "agent-~A"
                                 (string-downcase
                                  (symbol-name (agent-provider-id agent))))))
           (root (telemetry-context-child
                  base
                  :run-id run-id
                  :agent-id agent-id
                  :metadata (list :agent.run.id run-id))))
      (unwind-protect
           (with-telemetry-context (root)
             (call-with-telemetry-span
              "agent.run" :agent
              (lambda ()
                (setf (agent-run-state-telemetry-context state)
                      (current-telemetry-context))
                (%run-agent-loop state))
              :attributes (list :agent.provider
                                (string-downcase
                                 (symbol-name (agent-provider-id agent)))
                                :agent.model (agent-model agent)
                                :agent.run.id run-id)))
        (setf (%agent-running-p agent) nil)))))
