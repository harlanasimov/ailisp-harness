(in-package #:ailh-context-bridge)

(defclass context-governor (context-controller)
  ((token-meter :initarg :token-meter
                :reader context-governor-token-meter)
   (compaction-policy :initarg :compaction-policy
                      :initform nil
                      :reader context-governor-compaction-policy)
   (spill-policy :initarg :spill-policy
                 :initform nil
                 :reader context-governor-spill-policy)
   (content-store :initarg :content-store
                  :initform nil
                  :reader context-governor-content-store))
  (:documentation "Agent-side context controller combining token metering,
compaction, overflow recovery, and oversized tool-output spill storage.
Specializes the agent runtime context protocol for the concrete agent event log."))

(defun make-context-governor (&key token-meter
                                   compaction-policy
                                   spill-policy
                                   content-store)
  "Create a validated CONTEXT-GOVERNOR.

TOKEN-METER, COMPACTION-POLICY, SPILL-POLICY, and CONTENT-STORE are required
injected collaborators."
  (check-type token-meter token-meter)
  (check-type compaction-policy compaction-policy)
  (check-type spill-policy spill-policy)
  (unless (typep content-store 'content-store)
    (error 'invalid-content-store
           :reason (format nil "Content store must be a CONTENT-STORE, got ~S."
                           content-store)))
  (make-instance 'context-governor
                 :token-meter token-meter
                 :compaction-policy compaction-policy
                 :spill-policy spill-policy
                 :content-store content-store))

(defmethod context-controller-for-run ((governor context-governor)
                                       run &key model budget context)
  (declare (ignore run context))
  (let* ((base-meter (context-governor-token-meter governor))
         (effective-model (or model (token-meter-model base-meter)))
         (effective-budget (or budget (token-meter-budget base-meter))))
    (make-context-governor
     :token-meter (make-token-meter
                   :model effective-model
                   :budget effective-budget)
     :compaction-policy (context-governor-compaction-policy governor)
     :spill-policy (context-governor-spill-policy governor)
     :content-store (context-governor-content-store governor))))

(defun %governor-turn-and-step (state)
  (values (agent-run-state-current-turn state)
          (agent-run-state-current-step state)))

(defmethod agent-context-prepare-request ((governor context-governor)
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

(defmethod agent-context-recover-request ((governor context-governor)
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

(defmethod agent-context-observe-response ((governor context-governor)
                                           state request response
                                           &optional context)
  (declare (ignore state context))
  (let ((usage (completion-response-usage response)))
    (when usage
      (token-meter-record-usage (context-governor-token-meter governor)
                                request usage)))
  nil)

(defmethod agent-context-report ((governor context-governor) agent
                                 &key request context)
  (declare (ignore context))
  (let* ((meter (context-governor-token-meter governor))
         (budget (token-meter-budget meter))
         (run-p (typep agent 'run))
         (effective-request
           (or request
               (if run-p
                   (make-completion-request
                    :model (token-meter-model meter)
                    :messages nil)
                   (make-completion-request
                    :model (agent-model agent)
                    :messages (conversation-messages (agent-conversation agent))
                    :temperature (agent-temperature agent)
                    :max-tokens (agent-max-tokens agent)
                    :tools (agent-runtime-tool-definitions agent)))))
         (estimated (estimate-request-tokens meter effective-request))
         (pressure (context-budget-pressure
                    budget estimated
                    :request-max-tokens (completion-request-max-tokens effective-request)))
         (log (and (not run-p) (agent-event-log agent)))
         (compaction-events
           (if log
               (loop for event in (agent-runtime-log-events log)
                     when (eq :compaction (agent-runtime-event-type event))
                       collect event)
               nil))
         (last-compaction (and compaction-events (car (last compaction-events))))
         (policy (context-governor-compaction-policy governor)))
    (list :estimated-tokens estimated
          :pressure pressure
          :budget (list :name (context-budget-name budget)
                        :context-window (context-budget-context-window budget)
                        :output-reserve (context-budget-output-reserve budget)
                        :pressure-threshold (context-budget-pressure-threshold budget)
                        :critical-threshold (context-budget-critical-threshold budget))
          :usage-anchors (token-meter-anchors meter)
          :compaction-policy (list :keep-recent-turns (compaction-policy-keep-recent-turns policy)
                                   :keep-recent-events (compaction-policy-keep-recent-events policy)
                                   :prune-tool-results-p (compaction-policy-prune-tool-results-p policy)
                                   :keep-recent-tool-results (compaction-policy-keep-recent-tool-results policy)
                                   :max-summary-chars (compaction-policy-max-summary-chars policy))
          :compaction-count (length compaction-events)
          :last-compaction (when last-compaction
                             (list :sequence (agent-runtime-event-sequence last-compaction)
                                   :strategy (compaction-event-strategy last-compaction)
                                   :reason (compaction-event-reason last-compaction)
                                   :start-sequence (compaction-event-start-sequence last-compaction)
                                   :end-sequence (compaction-event-end-sequence last-compaction)
                                   :pruned-count (length (compaction-event-pruned-sequences last-compaction)))))))

(defmethod agent-compact-context ((governor context-governor) agent &key reason)
  (let ((log (agent-event-log agent)))
    (let ((result
            (compact-now
             log
             :meter (context-governor-token-meter governor)
             :policy (context-governor-compaction-policy governor)
             :reason (or reason "Manual context compaction.")
             :turn nil
             :step nil)))
      (list :compacted-p (compaction-result-compacted-p result)
            :strategy (compaction-result-strategy result)
            :reason (compaction-result-reason result)
            :summary (compaction-result-summary result)
            :tokens-before (compaction-result-tokens-before result)
            :tokens-after (compaction-result-tokens-after result)))))

(defmethod agent-context-project-tool-output ((governor context-governor)
                                              state tool-call-id tool-name observation)
  (declare (ignore state))
  (let* ((rfc-style-p (and (not (stringp observation)) (not (null observation))))
         (effective-observation (if rfc-style-p
                                    (if (stringp tool-name) tool-name
                                        (princ-to-string tool-name))
                                    observation))
         (effective-tool-name (if rfc-style-p :run-tool tool-name)))
  (multiple-value-bind (artifact effective-observation)
      (spill-tool-output (context-governor-content-store governor)
                         effective-observation
                         :policy (context-governor-spill-policy governor)
                         :tool-id effective-tool-name
                         :tool-call-id tool-call-id)
    (list :observation effective-observation
          :artifact (and artifact (artifact-to-plist artifact))))))


;;; RFC-0009 run-level context controller methods

(defmethod prepare-run-context ((governor context-governor) run request context)
  (declare (ignore context))
  (let* ((request-data (cond
                         ((listp request) request)
                         (t nil)))
         (sources (and request-data (getf request-data :context-sources)))
         (segments (and request-data (getf request-data :segments)))
         (messages (and request-data (getf request-data :messages)))
         (tools (and request-data (getf request-data :tool-definitions))))
    (if (or sources segments messages tools)
        (let ((snapshot (assemble-context-snapshot
                         :run-id (and (typep run (quote run)) (run-id run))
                         :session-id (and request-data (getf request-data :session-id))
                         :context-sources sources
                         :segments segments
                         :messages messages
                         :tool-definitions tools
                         :model (and request-data (getf request-data :model)))))
          (list :request request
                :context-snapshot snapshot
                :snapshot (context-snapshot-data snapshot)))
        request)))

(defmethod compact-run-context ((governor context-governor) run
                                &key reason budget context)
  (declare (ignore governor run budget context))
  (list :compacted-p nil
        :strategy nil
        :reason (or reason "Run-level compaction requested.")
        :summary nil
        :tokens-before nil
        :tokens-after nil))
