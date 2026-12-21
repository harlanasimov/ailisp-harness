(in-package #:lisp-harness.agent)

(defun %build-completion-request (agent)
  (make-completion-request
   :model (agent-model agent)
   :messages (conversation-messages (agent-conversation agent))
   :temperature (agent-temperature agent)
   :max-tokens (agent-max-tokens agent)
   :tools (tool-registry-definitions (agent-tool-registry agent))))

(defun %execute-and-record-tool-call (agent trace turn conversation tool-call)
  (let* ((tool-id (tool-call-name tool-call))
         (definition (tool-registry-find (agent-tool-registry agent) tool-id))
         (arguments (tool-call-arguments tool-call)))
    (handler-case
        (let* ((execution-context
                 (make-tool-execution-context
                  :context (agent-context agent)
                  :definition definition))
               (result (if definition
                           (execute-tool-call (agent-tool-executor agent)
                                              tool-call
                                              execution-context)
                           (error 'unknown-tool :tool-id tool-id)))
               (observation (if (stringp result)
                                result
                                (format nil "~A" result))))
          (conversation-append-message
           conversation
           (make-tool-message observation
                              :tool-call-id (tool-call-id tool-call)
                              :tool-name tool-id))
          (agent-trace-add-step
           trace
           (make-tool-step :turn turn
                           :tool-call tool-call
                           :arguments arguments
                           :result observation
                           :status :ok))
          observation)
      (error (condition)
        (let ((observation (format nil "Tool error: ~A" condition)))
          (conversation-append-message
           conversation
           (make-tool-message observation
                              :tool-call-id (tool-call-id tool-call)
                              :tool-name tool-id))
          (agent-trace-add-step
           trace
           (make-tool-step :turn turn
                           :tool-call tool-call
                           :arguments arguments
                           :result observation
                           :status :error
                           :condition condition))
          observation)))))

(defun %run-agent-loop (agent max-turns)
  (let ((conversation (agent-conversation agent))
        (trace (agent-trace agent))
        (last-response nil)
        (last-assistant-message nil))
    (loop for turn from 1 to max-turns
          do (let ((request nil)
                   (response nil))
               (handler-case
                   (progn
                     (setf request (%build-completion-request agent))
                     (setf response
                           (complete-with-context
                            (agent-context agent)
                            (agent-provider-id agent)
                            request
                            :retry-policy (agent-retry-policy agent)
                            :timeout (agent-timeout agent)))
                     (agent-trace-add-step
                      trace
                      (make-model-step :turn turn
                                       :request request
                                       :response response))
                     (let* ((message (completion-response-message response))
                            (tool-calls (message-tool-calls message)))
                       (setf last-response response
                             last-assistant-message message)
                       (conversation-append-message conversation message)
                       (if tool-calls
                           (dolist (tool-call tool-calls)
                             (%execute-and-record-tool-call
                              agent trace turn conversation tool-call))
                           (return-from %run-agent-loop
                             (make-instance '<agent-run-result>
                                            :final-message message
                                            :stop-reason :completed
                                            :turns turn
                                            :last-response response)))))
                 (error (condition)
                   (agent-trace-add-step
                    trace
                    (make-model-step :turn turn
                                     :request request
                                     :response nil
                                     :status :error
                                     :condition condition))
                   (error condition))))
          finally (return-from %run-agent-loop
                    (make-instance '<agent-run-result>
                                   :final-message last-assistant-message
                                   :stop-reason :max-turns
                                   :turns max-turns
                                   :last-response last-response)))))

(defun run-agent (agent &key max-turns)
  "Run AGENT's bounded model/tool turn loop and return an <AGENT-RUN-RESULT>.

Each turn calls the provider with the current conversation and registered tool
definitions. When the assistant returns tool calls, each call is executed,
recorded as a <TOOL-STEP>, and appended as a :tool observation before the next
turn. A response without tool calls completes the run with stop reason
:COMPLETED. If MAX-TURNS (default AGENT-MAX-TURNS) model calls occur without a
final response, the run stops with :MAX-TURNS.

Provider failures record an errored <MODEL-STEP> and are re-signaled. Tool
execution failures are converted into error observation messages and recorded
as errored <TOOL-STEP>s so the model can continue."
  (check-type agent <agent>)
  (when (and max-turns (not (and (integerp max-turns) (plusp max-turns))))
    (error 'invalid-agent-configuration
           :reason (format nil "Max turns must be NIL or a positive integer, got ~S."
                           max-turns)))
  (when (%agent-running-p agent)
    (error 'agent-already-running))
  (let ((effective-max-turns (or max-turns (agent-max-turns agent))))
    (setf (%agent-running-p agent) t)
    (unwind-protect
         (%run-agent-loop agent effective-max-turns)
      (setf (%agent-running-p agent) nil))))
