(in-package #:lisp-harness.agent)

(defun %agent-log (state)
  (agent-event-log (agent-run-state-agent state)))

(defun %append-state-event (state event)
  (session-log-append (%agent-log state) event))

(defun %current-positive-turn (state)
  (let ((turn (agent-run-state-current-turn state)))
    (and (plusp turn) turn)))

(defun %current-positive-step (state)
  (let ((step (agent-run-state-current-step state)))
    (and (plusp step) step)))

(defun %call-agent-checkpoint (state reason &rest info)
  (let ((function (agent-checkpoint-function (agent-run-state-agent state))))
    (when function
      (funcall function
               (append (%run-state-hook-info state :reason reason) info))))
  nil)

(defun %signal-if-cancelled (state)
  (let ((token (agent-run-state-cancellation-token state)))
    (when (cancellation-token-cancelled-p token)
      (let ((reason (or (cancellation-token-reason token)
                        "Agent run was cancelled.")))
        (%append-state-event
         state
         (make-interruption-event
          :turn (%current-positive-turn state)
          :step (%current-positive-step state)
          :kind :cancel
          :reason reason))
        (error (make-condition 'agent-cancelled :reason reason))))))

(defun %retry-delay (agent condition attempt)
  (let* ((policy (agent-retry-policy agent))
         (delay (retry-policy-delay policy attempt)))
    (if (typep condition 'provider-rate-limit-error)
        (let ((retry-after (provider-rate-limit-error-retry-after condition)))
          (if (and (realp retry-after) (>= retry-after 0))
              (max delay retry-after)
              delay))
        delay)))

(defun %permission-summary (permission)
  (if permission
      (list :present-p t
            :tool-id (tool-permission-tool-id permission)
            :risk-level (tool-permission-risk-level permission)
            :requires-approval-p (tool-permission-requires-approval-p permission)
            :filesystem-read-roots
            (mapcar (lambda (path) (namestring path))
                    (tool-permission-filesystem-read-roots permission))
            :filesystem-write-roots
            (mapcar (lambda (path) (namestring path))
                    (tool-permission-filesystem-write-roots permission))
            :process-executables
            (mapcar (lambda (path) (namestring path))
                    (tool-permission-process-executables permission))
            :process-working-directories
            (mapcar (lambda (path) (namestring path))
                    (tool-permission-process-working-directories permission)))
      (list :present-p nil
            :requires-approval-p nil)))

(defun %tool-outcome-for-condition (condition)
  (cond
    ((or (typep condition 'tool-approval-denied)
         (typep condition 'tool-permission-denied))
     :denied)
    (t :error)))

(defun %tool-execution-observer (state turn step)
  (let ((log (%agent-log state)))
    (lambda (event)
      (let* ((kind (getf event :event))
             (tool-call (getf event :tool-call))
             (tool-id (getf event :tool-id))
             (arguments (copy-list (getf event :arguments)))
             (permission (getf event :permission)))
        (ecase kind
          (:permission
           (session-log-append
            log
            (make-permission-event
             :turn turn
             :step step
             :tool-call-id (tool-call-id tool-call)
             :tool-id tool-id
             :arguments arguments
             :permission-summary (%permission-summary permission))))
          (:approval-request
           (session-log-append
            log
            (make-approval-event
             :turn turn
             :step step
             :tool-call-id (tool-call-id tool-call)
             :tool-id tool-id
             :phase :requested
             :approved-p nil
             :reason nil
             :arguments arguments)))
          (:approval-decision
           (let ((reason (getf event :reason)))
             (session-log-append
              log
              (make-approval-event
               :turn turn
               :step step
               :tool-call-id (tool-call-id tool-call)
               :tool-id tool-id
               :phase :decided
               :approved-p (and (getf event :approved-p) t)
               :reason (cond ((null reason) nil)
                             ((stringp reason) reason)
                             (t (princ-to-string reason)))
               :arguments arguments))))
          (:side-effect-intent
           (session-log-append
            log
            (make-tool-intent-event
             :turn turn
             :step step
             :tool-call-id (tool-call-id tool-call)
             :tool-id tool-id
             :arguments arguments
             :side-effect-p t))
           (%call-agent-checkpoint
            state :tool-side-effect
            :tool-call-id (tool-call-id tool-call)
            :tool-id tool-id)))))))

(defun %build-completion-request (agent)
  (make-completion-request
   :model (agent-model agent)
   :messages (conversation-messages (agent-conversation agent))
   :temperature (agent-temperature agent)
   :max-tokens (agent-max-tokens agent)
   :tools (tool-registry-definitions (agent-tool-registry agent))))

(defun %prepare-request (state request)
  (let ((prepared
          (%call-agent-hook
           (agent-run-state-hooks state)
           :prepare-request
           (%run-state-hook-info state :request request))))
    (cond
      ((null prepared) request)
      ((typep prepared '<completion-request>) prepared)
      (t
       (error 'invalid-agent-hook
              :reason
              (format nil "Prepare-request hook returned ~S, not a <COMPLETION-REQUEST>."
                      prepared))))))

(defun %emit-stream-event (state attempt stream-event)
  (let* ((turn (agent-run-state-current-turn state))
         (step (agent-run-state-current-step state)))
    (%append-state-event
     state
     (make-assistant-stream-event
      :turn turn
      :step step
      :attempt attempt
      :stream-event stream-event))
    (%call-agent-hook
     (agent-run-state-hooks state)
     :assistant-stream
     (%run-state-hook-info state :attempt attempt :stream-event stream-event)))
  stream-event)

(defun %emit-completion-stream-summary (state response attempt)
  (let ((message (completion-response-message response)))
    (let ((content (message-content message)))
      (when (plusp (length content))
        (%emit-stream-event state attempt (make-text-delta content))))
    (%emit-stream-event
     state attempt
     (make-stream-finish
      :finish-reason (completion-response-finish-reason response)
      :usage (completion-response-usage response)))))

(defun %call-model-stream (state request attempt)
  (let* ((agent (agent-run-state-agent state))
         (provider-id (agent-provider-id agent))
         (stream (stream-once-with-context
                  (agent-context agent)
                  provider-id
                  request
                  :timeout (agent-timeout agent)))
         (pieces '())
         (finish-reason nil)
         (usage nil))
    (unwind-protect
         (loop for event =
                 (handler-case
                     (llm-stream-next stream)
                   (provider-error (condition)
                     (error condition))
                   (error (condition)
                     (error (make-provider-error
                             :unexpected
                             provider-id
                             :message (format nil "Unexpected stream error from provider ~S: ~A"
                                              provider-id condition)
                             :cause condition))))
               while event
               do (%signal-if-cancelled state)
                  (%emit-stream-event state attempt event)
                  (%signal-if-cancelled state)
                  (cond
                    ((typep event '<text-delta>)
                     (push (text-delta-text event) pieces))
                    ((typep event '<stream-finish>)
                     (setf finish-reason (stream-finish-finish-reason event)
                           usage (stream-finish-usage event)))))
      (llm-stream-close stream))
    (%signal-if-cancelled state)
    (make-completion-response
     :message (make-assistant-message
               (with-output-to-string (output)
                 (dolist (piece (nreverse pieces))
                   (write-string piece output))))
     :finish-reason (or finish-reason :stop)
     :model (completion-request-model request)
     :usage usage)))

(defun %call-model-once (state request attempt)
  (let ((agent (agent-run-state-agent state)))
    (if (agent-streaming-p agent)
        (%call-model-stream state request attempt)
        (let ((response (complete-once-with-context
                         (agent-context agent)
                         (agent-provider-id agent)
                         request
                         :timeout (agent-timeout agent))))
          (%emit-completion-stream-summary state response attempt)
          (%signal-if-cancelled state)
          response))))

(defun %run-model-step (state)
  (let* ((agent (agent-run-state-agent state))
         (hooks (agent-run-state-hooks state))
         (turn (agent-run-state-current-turn state))
         (step (1+ (agent-run-state-current-step state)))
         (attempt 0)
         (request nil)
         (step-open nil)
         (attempt-open nil)
         (max-attempts (retry-policy-max-attempts (agent-retry-policy agent))))
    (%transition-run-state state :model-step :step step :kind :model)
    (handler-case
        (progn
          (%call-agent-hook hooks :pre-step
                            (%run-state-hook-info state :kind :model))
          (%signal-if-cancelled state)
          (setf request (%prepare-request state (%build-completion-request agent)))
          (%append-state-event
           state
           (make-tool-schema-snapshot-event
            :turn turn
            :step step
            :definitions (copy-list (completion-request-tools request))))
          (%append-state-event
           state
           (make-step-start-event
            :turn turn
            :step step
            :kind :model
            :request request))
          (setf step-open t)
          (loop
            (incf attempt)
            (%signal-if-cancelled state)
            (%append-state-event
             state
             (make-assistant-attempt-start-event
              :turn turn
              :step step
              :attempt attempt))
            (setf attempt-open t)
            (%call-agent-checkpoint state :model-request :attempt attempt)
            (handler-case
                (let ((response (%call-model-once state request attempt)))
                  (%signal-if-cancelled state)
                  (%append-state-event
                   state
                   (make-assistant-attempt-end-event
                    :turn turn
                    :step step
                    :attempt attempt
                    :status :ok
                    :response response))
                  (setf attempt-open nil)
                  (%append-state-event
                   state
                   (make-message-event
                    :message (completion-response-message response)
                    :delivery :normal
                    :turn turn
                    :step step))
                  (%append-state-event
                   state
                   (make-step-end-event
                    :turn turn
                    :step step
                    :kind :model
                    :status :ok))
                  (setf step-open nil)
                  (return response))
              (agent-cancelled (condition)
                (error condition))
              (error (condition)
                (%append-state-event
                 state
                 (make-assistant-attempt-end-event
                  :turn turn
                  :step step
                  :attempt attempt
                  :status :error
                  :condition condition))
                (setf attempt-open nil)
                (let* ((retryable (retryable-error-p condition))
                       (will-retry (and retryable (< attempt max-attempts)))
                       (delay (when will-retry (%retry-delay agent condition attempt))))
                  (%call-agent-hook
                   hooks :request-error
                   (%run-state-hook-info
                    state
                    :attempt attempt
                    :condition condition
                    :retryable-p retryable
                    :will-retry-p will-retry
                    :delay delay))
                  (%signal-if-cancelled state)
                  (if will-retry
                      (progn
                        (%append-state-event
                         state
                         (make-retry-event
                          :turn turn
                          :step step
                          :attempt attempt
                          :delay delay
                          :condition condition))
                        (when (and delay (plusp delay))
                          (funcall (agent-sleep-function agent) delay))
                        nil)
                      (progn
                        (%append-state-event
                         state
                         (make-step-end-event
                          :turn turn
                          :step step
                          :kind :model
                          :status :error
                          :condition condition))
                        (setf step-open nil)
                        (error condition))))))))
      (agent-cancelled (condition)
        (when attempt-open
          (%append-state-event
           state
           (make-assistant-attempt-end-event
            :turn turn
            :step step
            :attempt attempt
            :status :cancelled
            :condition condition))
          (setf attempt-open nil))
        (when step-open
          (%append-state-event
           state
           (make-step-end-event
            :turn turn
            :step step
            :kind :model
            :status :cancelled
            :condition condition))
          (setf step-open nil))
        (error condition))
      (error (condition)
        (when attempt-open
          (%append-state-event
           state
           (make-assistant-attempt-end-event
            :turn turn
            :step step
            :attempt attempt
            :status :error
            :condition condition))
          (setf attempt-open nil))
        (when step-open
          (%append-state-event
           state
           (make-step-end-event
            :turn turn
            :step step
            :kind :model
            :status :error
            :condition condition))
          (setf step-open nil))
        (error condition)))))

(defun %run-tool-step (state tool-call)
  (let* ((agent (agent-run-state-agent state))
         (hooks (agent-run-state-hooks state))
         (turn (agent-run-state-current-turn state))
         (step (1+ (agent-run-state-current-step state)))
         (tool-id (tool-call-name tool-call))
         (tool-call-id (tool-call-id tool-call))
         (status :ok)
         (outcome :completed)
         (condition nil)
         (observation nil))
    (%transition-run-state state :tool-step :step step :kind :tool)
    (%call-agent-hook hooks :pre-step
                      (%run-state-hook-info state
                                            :kind :tool
                                            :tool-call tool-call))
    (%append-state-event
     state
     (make-step-start-event :turn turn :step step :kind :tool))
    (%append-state-event
     state
     (make-tool-call-event :turn turn :step step :tool-call tool-call))
    (handler-case
        (progn
          (%signal-if-cancelled state)
          (let* ((definition (tool-registry-find (agent-tool-registry agent) tool-id))
                 (result
                   (if definition
                       (let ((execution-context
                               (make-tool-execution-context
                                :context (agent-context agent)
                                :definition definition
                                :observer (%tool-execution-observer state turn step))))
                         (execute-tool-call (agent-tool-executor agent)
                                            tool-call
                                            execution-context))
                       (error 'unknown-tool :tool-id tool-id))))
            (setf observation (if (stringp result)
                                  result
                                  (format nil "~A" result)))))
      (agent-cancelled (cancelled)
        (setf status :cancelled
              outcome :cancelled
              condition cancelled
              observation (format nil "Tool call cancelled: ~A"
                                  (agent-cancelled-reason cancelled))))
      (error (c)
        (setf status :error
              outcome (%tool-outcome-for-condition c)
              condition c
              observation (format nil "Tool error: ~A" c))))
    (%append-state-event
     state
     (make-tool-result-event
      :turn turn
      :step step
      :tool-call-id tool-call-id
      :tool-name tool-id
      :observation observation
      :status status
      :outcome outcome
      :condition condition))
    (%append-state-event
     state
     (make-step-end-event
      :turn turn
      :step step
      :kind :tool
      :status status
      :condition condition))
    (when (eq status :cancelled)
      (error condition))
    observation))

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

(defun %run-turn (state turn)
  (let* ((agent (agent-run-state-agent state))
         (hooks (agent-run-state-hooks state))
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
               (%call-agent-hook
                hooks :turn-stopping
                (%run-state-hook-info
                 state
                 :stop-reason stop-reason
                 :condition condition
                 :final-message (agent-run-state-last-assistant-message state)))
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
                 (dolist (tool-call tool-calls)
                   (%run-tool-step state tool-call))
                 (if (>= turn (agent-run-state-max-turns state))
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

(defun make-agent-run-result (state)
  (make-instance '<agent-run-result>
                 :final-message (agent-run-state-last-assistant-message state)
                 :stop-reason (agent-run-state-stop-reason state)
                 :turns (agent-run-state-turns state)
                 :last-response (agent-run-state-last-response state)))

(defun %run-agent-loop (state)
  (let ((max-turns (agent-run-state-max-turns state)))
    (handler-case
        (loop for turn from 1 to max-turns
              do (%signal-if-cancelled state)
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
      (error (condition)
        (%transition-run-state state :error
                               :stop-reason :error
                               :condition condition)
        (error condition)))))

(defun run-agent (agent &key max-turns hooks cancellation-token)
  "Run AGENT through the explicit event-sourced turn/step state machine.

Each turn logs a <TURN-START-EVENT>, drains queued steer messages, runs one
model step (with per-step tool-schema snapshot and durable retry/attempt
events), executes requested tool steps through the guarded executor with
permission/approval/intent events, and logs a <TURN-END-EVENT>. Injected
messages are logged immediately; steer messages are delivered at the next model
step; followup messages are delivered after a turn completes when budget
remains. Cancellation tokens and interrupt events stop the run cooperatively.
HOOKS and CANCELLATION-TOKEN override the agent's configured values for this
run.

The event log is the source of truth for conversation messages and trace steps.
Provider failures are re-signaled after durable attempt and step error events
are recorded; tool failures become error observations so the model can
continue."
  (check-type agent <agent>)
  (when (and max-turns (not (and (integerp max-turns) (plusp max-turns))))
    (error 'invalid-agent-configuration
           :reason (format nil "Max turns must be NIL or a positive integer, got ~S."
                           max-turns)))
  (when hooks
    (check-type hooks <agent-hooks>))
  (when cancellation-token
    (check-type cancellation-token <cancellation-token>))
  (when (%agent-running-p agent)
    (error 'agent-already-running))
  (let* ((effective-max-turns (or max-turns (agent-max-turns agent)))
         (effective-hooks (or hooks (agent-hooks agent)))
         (effective-token (or cancellation-token
                              (agent-cancellation-token agent)))
         (state (make-agent-run-state :agent agent
                                      :max-turns effective-max-turns
                                      :hooks effective-hooks
                                      :cancellation-token effective-token)))
    (setf (slot-value agent 'cancellation-token) effective-token
          (agent-last-run-state agent) state)
    (setf (%agent-running-p agent) t)
    (unwind-protect
         (%run-agent-loop state)
      (setf (%agent-running-p agent) nil))))
