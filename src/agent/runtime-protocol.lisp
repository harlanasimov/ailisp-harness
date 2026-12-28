(in-package #:ailh-agent-runtime)

;;; Agent implementation of the agent runtime protocol

(defmethod agent-runtime-event-type ((event session-event))
  (session-event-type event))

(defmethod agent-runtime-event-sequence ((event session-event))
  (session-event-sequence event))

(defmethod agent-runtime-query-events ((runtime agent)
                                       &key type after-sequence limit)
  (agent-runtime-filter-events
   (session-log-events (agent-event-log runtime))
   :type type
   :after-sequence after-sequence
   :limit limit))

(defmethod agent-runtime-tool-definition ((runtime agent) tool-id)
  (tool-registry-find (agent-tool-registry runtime) tool-id))

(defmethod agent-runtime-tool-definitions ((runtime agent))
  (copy-list (tool-registry-definitions (agent-tool-registry runtime))))

(defmethod agent-runtime-dispatch-tool ((runtime agent) tool-call
                                        &key state definition observer)
  (let* ((tool-id (tool-call-name tool-call))
         (resolved (or definition
                       (agent-runtime-tool-definition runtime tool-id))))
    (unless resolved
      (error 'unknown-tool :tool-id tool-id))
    (let* ((scope (agent-scope runtime))
           (execution-context
             (make-tool-execution-context
              :context (or (and scope (not (scope-disposed-p scope))
                                (scope-context scope))
                           (agent-context runtime))
              :scope (and scope (not (scope-disposed-p scope)) scope)
              :definition resolved
              :agent runtime
              :cancellation-token
              (or (and state (agent-run-state-cancellation-token state))
                  (agent-cancellation-token runtime))
              :observer observer)))
      (execute-tool-call (agent-tool-executor runtime)
                         tool-call
                         execution-context))))

(defmethod agent-runtime-observe-lifecycle ((runtime agent) kind info &key state)
  (let ((hooks (or (and state (agent-run-state-hooks state))
                   (agent-hooks runtime))))
    (case kind
      ((:pre-step :prepare-request :request-error
        :assistant-stream :tool-event :turn-stopping)
       (%call-agent-hook hooks kind info))
      (otherwise
       (error 'invalid-agent-hook
              :reason (format nil "Unknown agent lifecycle observation kind ~S."
                              kind))))))

(defmethod agent-runtime-run ((runtime agent)
                              &key max-turns hooks cancellation-token
                                (initial-turn 1))
  (run-agent runtime
             :max-turns max-turns
             :hooks hooks
             :cancellation-token cancellation-token
             :initial-turn initial-turn))
