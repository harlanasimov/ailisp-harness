(in-package #:ailh-agent-runtime)

;;; Agent Runtime Model Effect boundary

(defun %agent-model-effect-scope (agent)
  (let ((scope (agent-scope agent)))
    (and scope (not (scope-disposed-p scope)) scope)))

(defun %agent-model-effect-metadata (state attempt)
  (list :turn (agent-run-state-current-turn state)
        :step (agent-run-state-current-step state)
        :attempt attempt
        :streaming-p (agent-streaming-p (agent-run-state-agent state))))

(defun %agent-model-effect-cancelled (state condition)
  (error (make-condition
          'agent-cancelled
          :reason (or (provider-error-message condition)
                      (let ((token (agent-run-state-cancellation-token state)))
                        (and token (cancellation-token-reason token)))
                      "Model request was cancelled."))))

(defun %submit-agent-model-complete (state request attempt)
  (let* ((agent (agent-run-state-agent state))
         (context (agent-context agent))
         (pipeline (context-model-effect-pipeline context))
         (token (agent-run-state-cancellation-token state))
         (effect (make-model-complete-effect
                  request
                  :provider-id (agent-provider-id agent)
                  :context context
                  :scope (%agent-model-effect-scope agent)
                  :cancellation-token token
                  :deadline (agent-timeout agent)
                  :timeout (agent-timeout agent)
                  :metadata (%agent-model-effect-metadata state attempt))))
    (handler-case
        (submit-model-complete-effect pipeline effect)
      (model-request-cancelled (condition)
        (%agent-model-effect-cancelled state condition)))))

(defun %submit-agent-model-stream-open (state request attempt)
  (let* ((agent (agent-run-state-agent state))
         (context (agent-context agent))
         (pipeline (context-model-effect-pipeline context))
         (token (agent-run-state-cancellation-token state))
         (effect (make-model-stream-open-effect
                  request
                  :provider-id (agent-provider-id agent)
                  :context context
                  :scope (%agent-model-effect-scope agent)
                  :cancellation-token token
                  :deadline (agent-timeout agent)
                  :timeout (agent-timeout agent)
                  :metadata (%agent-model-effect-metadata state attempt))))
    (handler-case
        (submit-model-stream-open-effect pipeline effect)
      (model-request-cancelled (condition)
        (%agent-model-effect-cancelled state condition)))))
