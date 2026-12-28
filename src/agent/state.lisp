(in-package #:ailh-agent-runtime)

(defun make-agent-run-state (&key agent max-turns hooks cancellation-token
                                    (initial-turn 1))
  "Create an AGENT-RUN-STATE for one agent execution."
  (check-type agent agent)
  (check-type hooks agent-hook-set)
  (check-type cancellation-token cancellation-token)
  (unless (and (integerp max-turns) (plusp max-turns))
    (error 'invalid-agent-configuration
           :reason (format nil "Max turns must be a positive integer, got ~S." max-turns)))
  (unless (and (integerp initial-turn) (plusp initial-turn))
    (error 'invalid-agent-configuration
           :reason (format nil "Initial turn must be a positive integer, got ~S."
                           initial-turn)))
  (make-instance 'agent-run-state
                 :agent agent
                 :max-turns max-turns
                 :turn-limit (+ initial-turn max-turns -1)
                 :hooks hooks
                 :cancellation-token cancellation-token))

(defun %transition-run-state (state phase &key turn step kind stop-reason condition)
  "Move STATE to PHASE through the agent runtime protocol and return STATE."
  (handler-case
      (agent-runtime-transition-state state phase
                                      :turn turn
                                      :step step
                                      :kind kind
                                      :stop-reason stop-reason
                                      :condition condition)
    (invalid-agent-runtime-transition (condition)
      (error 'invalid-agent-configuration
             :reason (format nil "~A" condition)))))

(defun %run-state-hook-info (state &rest entries)
  (append (list :phase (agent-run-state-phase state)
                :turn (agent-run-state-current-turn state)
                :step (agent-run-state-current-step state)
                :kind (agent-run-state-current-kind state))
          entries))
