(in-package #:ailh-agent-runtime)

(defun %agent-log (state)
  (agent-event-log (agent-run-state-agent state)))

(defun %agent-telemetry-attributes (state &rest extra)
  (let ((agent (agent-run-state-agent state)))
    (append (list :agent.provider
                  (string-downcase (symbol-name (agent-provider-id agent)))
                  :agent.model (agent-model agent))
            extra)))

(defun %agent-record-metric (state name kind value attributes)
  (record-telemetry-metric
   (make-telemetry-metric
    :name name
    :kind kind
    :value value
    :attributes (append (%agent-telemetry-attributes state) attributes))))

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
         (typep condition 'tool-permission-denied)
         (typep condition 'tool-guard-denied)
         (typep condition 'sandbox-denied))
     :denied)
    ((typep condition 'tool-outcome-unknown)
     :unknown)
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
             :permission-summary (%permission-summary permission)
             :outcome :allowed)))
          (:guard
           (let ((reason (getf event :reason)))
             (session-log-append
              log
              (make-tool-guard-event
               :turn turn
               :step step
               :tool-call-id (tool-call-id tool-call)
               :tool-id tool-id
               :guard (getf event :guard)
               :allowed-p (and (getf event :allowed-p) t)
               :reason (cond ((null reason) nil)
                             ((stringp reason) reason)
                             (t (princ-to-string reason)))
               :arguments arguments))))
          (:sandbox
           (let* ((enforcement (getf event :enforcement))
                  (policy-summary (getf event :policy-summary))
                  (reason (getf event :reason)))
             (session-log-append
              log
              (make-sandbox-event
               :turn turn
               :step step
               :tool-call-id (tool-call-id tool-call)
               :tool-id tool-id
               :mode (or (getf event :mode)
                         (and policy-summary (getf policy-summary :mode))
                         :unknown)
               :backend-name (getf event :backend-name)
               :enforcement (copy-list enforcement)
               :allowed-p (and (getf event :allowed-p) t)
               :reason (cond ((null reason) nil)
                             ((stringp reason) reason)
                             (t (princ-to-string reason)))
               :policy-summary (copy-list policy-summary)
               :arguments arguments))))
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
   :tools (agent-runtime-tool-definitions agent)))

(defun %prepare-request (state request)
  (let* ((agent (agent-run-state-agent state))
         (prepared
           (agent-runtime-observe-lifecycle
            agent :prepare-request
            (%run-state-hook-info state :request request)
            :state state)))
    (cond
      ((null prepared) request)
      ((typep prepared 'completion-request) prepared)
      (t
       (error 'invalid-agent-hook
              :reason
              (format nil "Prepare-request hook returned ~S, not a COMPLETION-REQUEST."
                      prepared))))))

(defun %agent-context-controller-for-state (state)
  (agent-context-controller (agent-run-state-agent state)))

(defun %prepare-context-request (state request)
  (let ((controller (%agent-context-controller-for-state state)))
    (if (null controller)
        request
        (let ((prepared (agent-context-prepare-request controller state request)))
          (unless (typep prepared 'completion-request)
            (error 'invalid-agent-configuration
                   :reason
                   (format nil "Context controller returned ~S from prepare-request, not a COMPLETION-REQUEST."
                           prepared)))
          prepared))))

(defun %recover-context-request (state request condition attempt)
  (let ((controller (%agent-context-controller-for-state state)))
    (when controller
      (let ((replacement
              (agent-context-recover-request controller state request condition
                                             :attempt attempt)))
        (when replacement
          (unless (typep replacement 'completion-request)
            (error 'invalid-agent-configuration
                   :reason
                   (format nil "Context controller returned ~S from recover-request, not a COMPLETION-REQUEST."
                           replacement)))
          replacement)))))

(defun %observe-context-response (state request response)
  (let ((controller (%agent-context-controller-for-state state)))
    (when controller
      (agent-context-observe-response controller state request response)))
  response)

(defun %make-projected-artifact-event (result-event artifact)
  (unless (and (listp artifact) (evenp (length artifact)))
    (error 'invalid-agent-configuration
           :reason
           (format nil "Context controller tool artifact must be a property list, got ~S."
                   artifact)))
  (make-artifact-event
   :turn (session-event-turn result-event)
   :step (session-event-step result-event)
   :artifact-id (getf artifact :id)
   :kind (getf artifact :kind :artifact)
   :locator (getf artifact :locator)
   :media-type (getf artifact :media-type "text/plain")
   :size (getf artifact :size)
   :digest (getf artifact :digest)
   :source-sequence (session-event-sequence result-event)
   :metadata (getf artifact :metadata)))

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
    (agent-runtime-observe-lifecycle
     (agent-run-state-agent state) :assistant-stream
     (%run-state-hook-info state :attempt attempt :stream-event stream-event)
     :state state))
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
         (token (agent-run-state-cancellation-token state))
         (stream (stream-once-with-context
                  (agent-context agent)
                  provider-id
                  request
                  :timeout (agent-timeout agent)
                  :cancellation-token token))
         (accumulator (make-assistant-stream-accumulator)))
    (unwind-protect
         (handler-case
             (progn
               (loop for event =
                       (handler-case
                           (llm-stream-next stream)
                         (provider-error (condition)
                           (error condition))
                         (llm-stream-cancelled (condition)
                           (error condition))
                         (error (condition)
                           (error (make-provider-error
                                   :unexpected
                                   provider-id
                                   :code :unexpected
                                   :message (format nil "Unexpected stream error from provider ~S: ~A"
                                                    provider-id condition)
                                   :cause condition))))
                     while event
                     do (%signal-if-cancelled state)
                        (%emit-stream-event state attempt event)
                        (%signal-if-cancelled state)
                        (assistant-stream-accumulate accumulator event))
               (%signal-if-cancelled state)
               (assistant-stream-accumulator-response
                accumulator request
                :model (completion-request-model request)))
           (llm-stream-cancelled (condition)
             (error (make-condition
                     'agent-cancelled
                     :reason (or (llm-stream-cancelled-reason condition)
                                 "Stream was cancelled.")))))
      (llm-stream-close stream))))

(defun %call-model-once (state request attempt)
  (let ((agent (agent-run-state-agent state))
        (token (agent-run-state-cancellation-token state)))
    (%call-with-agent-fiber
     agent
     (lambda ()
       (if (agent-streaming-p agent)
           (%call-model-stream state request attempt)
           (let ((response (complete-once-with-context
                            (agent-context agent)
                            (agent-provider-id agent)
                            request
                            :timeout (agent-timeout agent)
                            :cancellation-token token)))
             (%emit-completion-stream-summary state response attempt)
             (%signal-if-cancelled state)
             response)))
     :name "agent-model-call"
     :cancellation-token token
     :metadata (list :kind :model
                     :turn (agent-run-state-current-turn state)
                     :step (agent-run-state-current-step state)
                     :attempt attempt))))

(defun %run-model-step-body (state)
  (let* ((agent (agent-run-state-agent state))
         (turn (agent-run-state-current-turn state))
         (step (1+ (agent-run-state-current-step state)))
         (attempt 0)
         (context-recoveries 0)
         (request nil)
         (step-open nil)
         (attempt-open nil)
         (max-attempts (retry-policy-max-attempts (agent-retry-policy agent))))
    (%transition-run-state state :model-step :step step :kind :model)
    (handler-case
        (progn
          (agent-runtime-observe-lifecycle
           agent :pre-step
           (%run-state-hook-info state :kind :model)
           :state state)
          (%signal-if-cancelled state)
          (setf request (%prepare-request state (%build-completion-request agent))
                request (%prepare-context-request state request))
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
                  (%observe-context-response state request response)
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
                       (provider-will-retry (and retryable (< attempt max-attempts)))
                       (provider-delay (when provider-will-retry
                                         (%retry-delay agent condition attempt)))
                       (context-replacement
                         (when (< context-recoveries
                                  (agent-max-context-recoveries agent))
                           (%recover-context-request state request condition attempt)))
                       (context-recovery-p (not (null context-replacement)))
                       (will-retry (and (not context-recovery-p) provider-will-retry))
                       (delay (if context-recovery-p 0 provider-delay)))
                  (agent-runtime-observe-lifecycle
                   agent :request-error
                   (%run-state-hook-info
                    state
                    :attempt attempt
                    :condition condition
                    :retryable-p retryable
                    :will-retry-p (or will-retry context-recovery-p)
                    :context-recovery-p context-recovery-p
                    :delay delay)
                   :state state)
                  (%signal-if-cancelled state)
                  (cond
                    (context-recovery-p
                     (incf context-recoveries)
                     (setf request context-replacement)
                     (%append-state-event
                      state
                      (make-retry-event
                       :turn turn
                       :step step
                       :attempt attempt
                       :delay 0
                       :condition condition))
                     nil)
                    (will-retry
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
                    (t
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

(defun %run-model-step (state)
  (let ((turn (agent-run-state-current-turn state))
        (step (1+ (agent-run-state-current-step state))))
    (call-with-telemetry-span
     "agent.model-step" :model
     (lambda ()
       (prog1 (%run-model-step-body state)
         (%agent-record-metric state "agent.model.steps" :counter 1
                               (list :agent.turn turn :agent.step step))))
     :attributes (%agent-telemetry-attributes
                  state
                  :agent.turn turn
                  :agent.step step))))

(defun %tool-outcome-values (condition)
  (cond
    ((null condition)
     (values :ok :completed nil))
    ((typep condition 'agent-cancelled)
     (values :cancelled :cancelled condition))
    ((typep condition 'tool-execution-cancelled)
     (values :cancelled :cancelled condition))
    ((typep condition 'tool-outcome-unknown)
     (values :unknown :unknown condition))
    (t
     (values :error (%tool-outcome-for-condition condition) condition))))

(defun %tool-observation-for (status condition result)
  (cond
    ((eq status :ok)
     (if (stringp result) result (format nil "~A" result)))
    ((eq status :cancelled)
     (format nil "Tool call cancelled: ~A"
             (if (typep condition 'agent-cancelled)
                 (agent-cancelled-reason condition)
                 (if (typep condition 'tool-execution-cancelled)
                     (tool-execution-cancelled-reason condition)
                     condition))))
    ((eq status :unknown)
     (format nil "Tool outcome unknown: ~A" condition))
    (t
     (format nil "Tool error: ~A" condition))))

(defun %finalize-tool-step (state turn step tool-call-id tool-id
                            status outcome condition observation)
  (let* ((controller (%agent-context-controller-for-state state))
         (projection
           (if controller
               (agent-context-project-tool-output controller state
                                                  tool-call-id tool-id observation)
               (list :observation observation :artifact nil)))
         (projected-observation (or (getf projection :observation) observation))
         (artifact (getf projection :artifact))
         (result-event
           (make-tool-result-event
            :turn turn
            :step step
            :tool-call-id tool-call-id
            :tool-name tool-id
            :observation projected-observation
            :status status
            :outcome outcome
            :condition condition)))
    (setf observation projected-observation)
    (%append-state-event state result-event)
    (when artifact
      (%append-state-event state
                           (%make-projected-artifact-event result-event artifact)))
    (%append-state-event
     state
     (make-step-end-event
      :turn turn
      :step step
      :kind :tool
      :status status
      :condition condition))
    (agent-runtime-observe-lifecycle
     (agent-run-state-agent state) :tool-event
     (append (list :phase :finished
                   :tool-call-id tool-call-id
                   :tool-id tool-id
                   :status status
                   :outcome outcome
                   :condition condition
                   :observation projected-observation)
             (%run-state-hook-info state))
     :state state)
    observation))

(defun %maybe-signal-tool-cancellation (condition)
  (when condition
    (cond
      ((typep condition 'agent-cancelled)
       (error condition))
      ((typep condition 'tool-execution-cancelled)
       (error (make-condition 'agent-cancelled
                              :reason (tool-execution-cancelled-reason condition))))))
  nil)

(defun %run-tool-step-body (state tool-call)
  (let* ((agent (agent-run-state-agent state))
         (turn (agent-run-state-current-turn state))
         (step (1+ (agent-run-state-current-step state)))
         (tool-id (tool-call-name tool-call))
         (tool-call-id (tool-call-id tool-call))
         (status :ok)
         (outcome :completed)
         (condition nil)
         (result nil))
    (%transition-run-state state :tool-step :step step :kind :tool)
    (agent-runtime-observe-lifecycle
     agent :pre-step
     (%run-state-hook-info state
                           :kind :tool
                           :tool-call tool-call)
     :state state)
    (%append-state-event
     state
     (make-step-start-event :turn turn :step step :kind :tool))
    (%append-state-event
     state
     (make-tool-call-event :turn turn :step step :tool-call tool-call))
    (agent-runtime-observe-lifecycle
     agent :tool-event
     (append (list :phase :started
                   :tool-call tool-call
                   :tool-call-id tool-call-id
                   :tool-id tool-id)
             (%run-state-hook-info state))
     :state state)
    (handler-case
        (progn
          (%signal-if-cancelled state)
          (let ((definition (agent-runtime-tool-definition agent tool-id)))
            (if definition
                (setf result
                      (agent-runtime-dispatch-tool
                       agent tool-call
                       :state state
                       :definition definition
                       :observer (%tool-execution-observer state turn step)))
                (error 'unknown-tool :tool-id tool-id))))
      (agent-cancelled (cancelled)
        (setf condition cancelled)
        (multiple-value-setq (status outcome) (%tool-outcome-values cancelled)))
      (error (c)
        (setf condition c)
        (multiple-value-setq (status outcome) (%tool-outcome-values c))))
    (let ((observation
            (%finalize-tool-step state turn step tool-call-id tool-id
                                 status outcome condition
                                 (%tool-observation-for status condition result))))
      (when (eq status :cancelled)
        (%maybe-signal-tool-cancellation condition))
      observation)))

(defun %run-tool-step (state tool-call)
  (let* ((turn (agent-run-state-current-turn state))
         (step (1+ (agent-run-state-current-step state)))
         (tool-id (tool-call-name tool-call))
         (tool-call-id (tool-call-id tool-call)))
    (call-with-telemetry-span
     "agent.tool-step" :tool
     (lambda ()
       (%run-tool-step-body state tool-call))
     :attributes (%agent-telemetry-attributes
                  state
                  :agent.turn turn
                  :agent.step step
                  :tool.id (string-downcase (symbol-name tool-id))
                  :tool.call_id (or tool-call-id "")))))

(defun %parallel-tool-worker (agent tool-call definition state
                              &key telemetry-context telemetry-collector)
  (flet ((run ()
           (let* ((events (make-array 0 :adjustable t :fill-pointer 0))
                  (observer (lambda (event)
                              (vector-push-extend event events))))
             (handler-case
                 (list :ok-p t
                       :result (agent-runtime-dispatch-tool
                                agent tool-call
                                :state state
                                :definition definition
                                :observer observer)
                       :condition nil
                       :events (coerce events 'list))
               (error (condition)
                 (list :ok-p nil
                       :result nil
                       :condition condition
                       :events (coerce events 'list)))))))
    (if telemetry-context
        (with-telemetry-context (telemetry-context)
          (if telemetry-collector
              (with-telemetry-collector (telemetry-collector)
                (run))
              (run)))
        (run))))

(defun %run-tool-step-batch (state infos)
  (let* ((agent (agent-run-state-agent state))
         (telemetry-context (current-telemetry-context))
         (telemetry-collector (current-telemetry-collector))
         (cancellation-token (agent-run-state-cancellation-token state))
         (fibers
           (mapcar
            (lambda (info)
              (let ((tool-call (getf info :tool-call))
                    (definition (getf info :definition)))
                (%start-agent-fiber
                 agent
                 (lambda ()
                   (%parallel-tool-worker
                    agent tool-call definition state
                    :telemetry-context telemetry-context
                    :telemetry-collector telemetry-collector))
                 :name "agent-tool-worker"
                 :cancellation-token cancellation-token
                 :metadata (list :kind :tool-worker
                                 :tool-id (tool-call-name tool-call)))))
            infos)))
    (unwind-protect
         (let* ((workers
                  (mapcar
                   (lambda (fiber)
                     (or (fiber-join fiber :signal-errors nil)
                         (list :ok-p nil
                               :result nil
                               :condition
                               (or (fiber-condition fiber)
                                   (make-condition
                                    'agent-cancelled
                                    :reason "Tool worker fiber was cancelled."))
                               :events nil)))
                   fibers))
                (cancellation nil))
      (loop for info in infos
            for worker in workers
            for tool-call = (getf info :tool-call)
            for turn = (getf info :turn)
            for step = (getf info :step)
            for tool-id = (tool-call-name tool-call)
            for tool-call-id = (tool-call-id tool-call)
            for condition = (getf worker :condition)
            for result = (getf worker :result)
            do (let ((observer (%tool-execution-observer state turn step)))
                 (dolist (event (getf worker :events))
                   (funcall observer event)))
               (multiple-value-bind (status outcome)
                   (if (getf worker :ok-p)
                       (values :ok :completed)
                       (%tool-outcome-values condition))
                 (when (eq status :cancelled)
                   (setf cancellation (or cancellation condition)))
                 (%finalize-tool-step
                  state turn step tool-call-id tool-id
                  status outcome condition
                  (%tool-observation-for status condition result))))
           (when cancellation
             (%maybe-signal-tool-cancellation cancellation))
           nil)
      (dolist (fiber fibers)
        (unless (fiber-completed-p fiber)
          (fiber-cancel fiber))))))

(defun %parallel-safe-tool-call-p (agent tool-call)
  (let ((definition (agent-runtime-tool-definition agent
                                                  (tool-call-name tool-call))))
    (and definition
         (eq (tool-definition-concurrency-safety definition) :parallel-safe))))

(defun %parallel-batch-eligible-p (agent calls)
  (and (platform-threading-supported-p)
       (agent-parallel-tool-execution-p agent)
       (> (length calls) 1)
       (every (lambda (call) (%parallel-safe-tool-call-p agent call)) calls)))

(defun %run-tool-step-batch-with-logging (state infos)
  (let ((turn (agent-run-state-current-turn state)))
    (dolist (info infos)
      (let* ((tool-call (getf info :tool-call))
             (definition (getf info :definition))
             (step (getf info :step)))
        (declare (ignore definition))
        (%transition-run-state state :tool-step :step step :kind :tool)
        (agent-runtime-observe-lifecycle
         (agent-run-state-agent state) :pre-step
         (%run-state-hook-info state
                               :kind :tool
                               :tool-call tool-call)
         :state state)
        (%append-state-event
         state
         (make-step-start-event :turn turn :step step :kind :tool))
        (%append-state-event
         state
         (make-tool-call-event :turn turn :step step :tool-call tool-call))
        (agent-runtime-observe-lifecycle
         (agent-run-state-agent state) :tool-event
         (append (list :phase :started
                       :tool-call tool-call
                       :tool-call-id (tool-call-id tool-call)
                       :tool-id (tool-call-name tool-call))
                 (%run-state-hook-info state))
         :state state)))
    (%run-tool-step-batch state infos)
    nil))

(defun %run-tool-calls (state tool-calls)
  (let ((remaining tool-calls))
    (loop while remaining
          do (let* ((agent (agent-run-state-agent state))
                    (first (car remaining)))
               (if (%parallel-safe-tool-call-p agent first)
                   (let ((batch '())
                         (tail remaining))
                     (loop while (and tail
                                      (%parallel-safe-tool-call-p agent (car tail)))
                           do (setf batch (append batch (list (car tail)))
                                    tail (cdr tail)))
                     (if (%parallel-batch-eligible-p agent batch)
                         (progn
                           (let ((infos '())
                                 (step (agent-run-state-current-step state)))
                             (dolist (call batch)
                               (incf step)
                               (setf (agent-run-state-current-step state) step)
                               (let ((definition
                                       (agent-runtime-tool-definition
                                        agent (tool-call-name call))))
                                 (setf infos
                                       (append infos
                                               (list (list :tool-call call
                                                           :definition definition
                                                           :turn (agent-run-state-current-turn state)
                                                           :step step))))))
                             (%run-tool-step-batch-with-logging state infos))
                           (setf remaining tail))
                         (progn
                           (%run-tool-step state first)
                           (setf remaining (cdr remaining)))))
                   (progn
                     (%run-tool-step state first)
                     (setf remaining (cdr remaining))))))
    nil))

