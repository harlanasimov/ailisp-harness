(in-package #:lisp-harness.context)

(defparameter *context-overflow-message-patterns*
  '("context length" "context window" "context_length_exceeded"
    "maximum context" "too many tokens" "token limit" "prompt is too long")
  "Case-insensitive provider message patterns classified as context overflow.")

(defun context-overflow-kind (condition)
  "Classify CONDITION's context-overflow kind, or NIL when it is unrelated."
  (cond
    ((and (typep condition 'provider-error)
          (eql (provider-error-status-code condition) 413))
     :status-413)
    ((typep condition 'provider-context-overflow-error)
     :provider-context-overflow)
    ((typep condition 'provider-error)
     (let ((message (string-downcase (or (provider-error-message condition) ""))))
       (when (some (lambda (pattern)
                     (not (null (search pattern message))))
                   *context-overflow-message-patterns*)
         :message-pattern)))
    (t nil)))

(defun context-overflow-condition-p (condition)
  "Return true when CONDITION represents a model context-window overflow."
  (not (null (context-overflow-kind condition))))

(defclass <context-governor> (<agent-context-controller>)
  ((token-meter :initarg :token-meter
                :reader context-governor-token-meter)
   (compaction-policy :initarg :compaction-policy
                      :initform (make-compaction-policy)
                      :reader context-governor-compaction-policy)
   (spill-policy :initarg :spill-policy
                 :initform (make-spill-policy)
                 :reader context-governor-spill-policy)
   (content-store :initarg :content-store
                  :initform (make-memory-content-store)
                  :reader context-governor-content-store))
  (:documentation "Agent context controller combining token metering, compaction,
overflow recovery, and oversized tool-output spill storage."))

(defun make-context-governor (&key token-meter
                                   (compaction-policy (make-compaction-policy))
                                   (spill-policy (make-spill-policy))
                                   (content-store (make-memory-content-store)))
  "Create a validated <CONTEXT-GOVERNOR>."
  (check-type token-meter <token-meter>)
  (check-type compaction-policy <compaction-policy>)
  (check-type spill-policy <spill-policy>)
  (unless (typep content-store '<content-store>)
    (error 'invalid-content-store
           :reason (format nil "Content store must be a <CONTENT-STORE>, got ~S."
                           content-store)))
  (make-instance '<context-governor>
                 :token-meter token-meter
                 :compaction-policy compaction-policy
                 :spill-policy spill-policy
                 :content-store content-store))

(defun %governor-turn-and-step (state)
  (values (agent-run-state-current-turn state)
          (agent-run-state-current-step state)))

(defmethod agent-context-prepare-request ((governor <context-governor>)
                                          state request)
  (let* ((agent (agent-run-state-agent state))
         (log (agent-event-log agent)))
    (multiple-value-bind (turn step) (%governor-turn-and-step state)
      (let ((result
              (compact-if-needed
               log
               (context-governor-token-meter governor)
               request
               :policy (context-governor-compaction-policy governor)
               :reason "Token pressure before model request."
               :turn turn
               :step step)))
        (if (compaction-result-compacted-p result)
            (request-with-log-messages request log)
            request)))))

(defmethod agent-context-recover-request ((governor <context-governor>)
                                          state request condition &key attempt)
  (declare (ignore attempt))
  (when (context-overflow-condition-p condition)
    (let* ((agent (agent-run-state-agent state))
           (log (agent-event-log agent)))
      (multiple-value-bind (turn step) (%governor-turn-and-step state)
        (let ((result
                (compact-now
                 log
                 :meter (context-governor-token-meter governor)
                 :request request
                 :policy (context-governor-compaction-policy governor)
                 :reason (format nil "Provider context overflow (~A): ~A"
                                 (context-overflow-kind condition)
                                 condition)
                 :strategy :overflow
                 :turn turn
                 :step step)))
          (when (compaction-result-compacted-p result)
            (request-with-log-messages request log)))))))

(defmethod agent-context-observe-response ((governor <context-governor>)
                                           state request response)
  (declare (ignore state))
  (let ((usage (completion-response-usage response)))
    (when usage
      (token-meter-record-usage (context-governor-token-meter governor)
                                request usage)))
  nil)

(defmethod agent-compact-context ((governor <context-governor>) agent &key reason)
  (let ((log (agent-event-log agent)))
    (let ((result
            (compact-now
             log
             :meter (context-governor-token-meter governor)
             :policy (context-governor-compaction-policy governor)
             :reason (or reason "Manual context compaction.")
             :turn 0
             :step 0)))
      (list :compacted-p (compaction-result-compacted-p result)
            :strategy (compaction-result-strategy result)
            :reason (compaction-result-reason result)
            :summary (compaction-result-summary result)
            :tokens-before (compaction-result-tokens-before result)
            :tokens-after (compaction-result-tokens-after result)))))

(defmethod agent-context-project-tool-output ((governor <context-governor>)
                                              state tool-call-id tool-name observation)
  (declare (ignore state))
  (multiple-value-bind (artifact effective-observation)
      (spill-tool-output (context-governor-content-store governor)
                         observation
                         :policy (context-governor-spill-policy governor)
                         :tool-id tool-name
                         :tool-call-id tool-call-id)
    (list :observation effective-observation
          :artifact (and artifact (artifact->plist artifact)))))
