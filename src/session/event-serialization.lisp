(in-package #:lisp-harness.session)

(defconstant +session-log-format-version+ 1
  "Version marker for serialized session event logs.")

(defun %stream-event-timing-plist (event)
  (append
   (when (stream-event-index event)
     (list :index (stream-event-index event)))
   (when (stream-event-elapsed-seconds event)
     (list :elapsed-seconds (stream-event-elapsed-seconds event)))))

(defun %encode-stream-event (event)
  (append
   (cond
     ((typep event '<block-start>)
      (list :block-start
            :block-index (block-start-block-index event)
            :block-type (block-start-block-type event)
            :metadata (block-start-metadata event)))
     ((typep event '<block-end>)
      (list :block-end
            :block-index (block-end-block-index event)
            :block-type (block-end-block-type event)
            :content-block (let ((block (block-end-content-block event)))
                             (and block (%encode-content-block block)))))
     ((typep event '<text-delta>)
      (append (list :text-delta
                    :text (text-delta-text event))
              (when (text-delta-block-index event)
                (list :block-index (text-delta-block-index event)))))
     ((typep event '<reasoning-delta>)
      (list :reasoning-delta
            :text (reasoning-delta-text event)
            :block-index (reasoning-delta-block-index event)))
     ((typep event '<tool-call-delta>)
      (list :tool-call-delta
            :block-index (tool-call-delta-block-index event)
            :tool-call-id (tool-call-delta-tool-call-id event)
            :tool-call-name (tool-call-delta-tool-call-name event)
            :arguments-delta (copy-list
                              (tool-call-delta-arguments-delta event))))
     ((typep event '<usage-event>)
      (list :usage-event
            :usage (%encode-token-usage (usage-event-usage event))))
     ((typep event '<stream-finish>)
      (append
       (list :stream-finish
             :finish-reason (stream-finish-finish-reason event)
             :usage (%encode-token-usage (stream-finish-usage event)))
       (when (stream-finish-error event)
         (list :error (%encode-condition (stream-finish-error event))))))
     (t
      (%invalid-data (format nil "Unsupported stream event ~S." event))))
   (%stream-event-timing-plist event)))

(defun %decode-stream-event (form)
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-data (format nil "Stream event must be a non-empty list, got ~S." form)))
  (let ((tag (first form))
        (plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-data (format nil "Stream event body must be a property list, got ~S." form)))
    (let ((timing (list :index (getf plist :index)
                        :elapsed-seconds (getf plist :elapsed-seconds))))
      (case tag
        (:block-start
         (apply #'make-block-start
                (getf plist :block-index)
                (getf plist :block-type)
                (append (list :metadata (getf plist :metadata)) timing)))
        (:block-end
         (apply #'make-block-end
                (getf plist :block-index)
                (getf plist :block-type)
                (append
                 (list :content-block
                       (let ((block (getf plist :content-block)))
                         (and block (%decode-content-block block))))
                 timing)))
        (:text-delta
         (apply #'make-text-delta
                (getf plist :text)
                (append (when (getf plist :block-index)
                          (list :block-index (getf plist :block-index)))
                        timing)))
        (:reasoning-delta
         (apply #'make-reasoning-delta
                (getf plist :text)
                (append (list :block-index (getf plist :block-index 0)) timing)))
        (:tool-call-delta
         (apply #'make-tool-call-delta
                (append
                 (list :block-index (getf plist :block-index 0)
                       :tool-call-id (getf plist :tool-call-id)
                       :tool-call-name (getf plist :tool-call-name)
                       :arguments-delta (getf plist :arguments-delta))
                 timing)))
        (:usage-event
         (apply #'make-usage-event
                (%decode-token-usage (getf plist :usage))
                timing))
        (:stream-finish
         (apply #'make-stream-finish
                (append
                 (list :finish-reason (getf plist :finish-reason :stop)
                       :usage (%decode-token-usage (getf plist :usage))
                       :error (%decode-condition (getf plist :error)))
                 timing)))
        (otherwise
         (%invalid-data (format nil "Unknown stream event type ~S." tag)))))))

(defun %encode-event-payload (event)
  (cond
    ((typep event '<message-event>)
     (list :message
           :message (%encode-message (message-event-message event))
           :delivery (message-event-delivery event)))
    ((typep event '<turn-start-event>)
     (list :turn-start))
    ((typep event '<turn-end-event>)
     (list :turn-end
           :status (turn-end-event-status event)
           :stop-reason (turn-end-event-stop-reason event)
           :condition (%encode-condition (turn-end-event-condition event))))
    ((typep event '<step-start-event>)
     (list :step-start
           :kind (step-start-event-kind event)
           :request (%encode-completion-request (step-start-event-request event))))
    ((typep event '<step-end-event>)
     (list :step-end
           :kind (step-end-event-kind event)
           :status (step-end-event-status event)
           :condition (%encode-condition (step-end-event-condition event))))
    ((typep event '<tool-schema-snapshot-event>)
     (list :tool-schema-snapshot
           :definitions (mapcar #'%encode-tool-definition
                                (tool-schema-snapshot-event-definitions event))))
    ((typep event '<assistant-attempt-start-event>)
     (list :assistant-attempt-start
           :attempt (assistant-attempt-start-event-attempt event)))
    ((typep event '<assistant-attempt-end-event>)
     (list :assistant-attempt-end
           :attempt (assistant-attempt-end-event-attempt event)
           :status (assistant-attempt-end-event-status event)
           :response (%encode-completion-response
                      (assistant-attempt-end-event-response event))
           :condition (%encode-condition
                       (assistant-attempt-end-event-condition event))))
    ((typep event '<assistant-stream-event>)
     (list :assistant-stream
           :attempt (assistant-stream-event-attempt event)
           :stream-event (%encode-stream-event
                          (assistant-stream-event-stream-event event))))
    ((typep event '<tool-call-event>)
     (list :tool-call
           :tool-call (%encode-tool-call (tool-call-event-tool-call event))))
    ((typep event '<permission-event>)
     (list :permission
           :tool-call-id (permission-event-tool-call-id event)
           :tool-id (permission-event-tool-id event)
           :arguments (copy-list (permission-event-arguments event))
           :permission-summary (copy-list (permission-event-permission-summary event))
           :outcome (permission-event-outcome event)))
    ((typep event '<approval-event>)
     (list :approval
           :tool-call-id (approval-event-tool-call-id event)
           :tool-id (approval-event-tool-id event)
           :phase (approval-event-phase event)
           :approved-p (approval-event-approved-p event)
           :reason (approval-event-reason event)
           :arguments (copy-list (approval-event-arguments event))))
    ((typep event '<tool-intent-event>)
     (list :tool-intent
           :tool-call-id (tool-intent-event-tool-call-id event)
           :tool-id (tool-intent-event-tool-id event)
           :arguments (copy-list (tool-intent-event-arguments event))
           :side-effect-p (tool-intent-event-side-effect-p event)))
    ((typep event '<tool-result-event>)
     (list :tool-result
           :tool-call-id (tool-result-event-tool-call-id event)
           :tool-name (tool-result-event-tool-name event)
           :observation (tool-result-event-observation event)
           :status (tool-result-event-status event)
           :outcome (tool-result-event-outcome event)
           :condition (%encode-condition (tool-result-event-condition event))))
    ((typep event '<retry-event>)
     (list :retry
           :attempt (retry-event-attempt event)
           :delay (retry-event-delay event)
           :condition (%encode-condition (retry-event-condition event))))
    ((typep event '<interruption-event>)
     (list :interruption
           :kind (interruption-event-kind event)
           :reason (interruption-event-reason event)))
    ((typep event '<closer-event>)
     (list :closer
           :target (closer-event-target event)
           :status (closer-event-status event)
           :reason (closer-event-reason event)))
    ((typep event '<tool-guard-event>)
     (list :tool-guard
           :tool-call-id (tool-guard-event-tool-call-id event)
           :tool-id (tool-guard-event-tool-id event)
           :guard (tool-guard-event-guard event)
           :allowed-p (tool-guard-event-allowed-p event)
           :reason (tool-guard-event-reason event)
           :arguments (copy-list (tool-guard-event-arguments event))))
    ((typep event '<sandbox-event>)
     (list :sandbox
           :tool-call-id (sandbox-event-tool-call-id event)
           :tool-id (sandbox-event-tool-id event)
           :mode (sandbox-event-mode event)
           :backend-name (sandbox-event-backend-name event)
           :enforcement (copy-list (sandbox-event-enforcement event))
           :allowed-p (sandbox-event-allowed-p event)
           :reason (sandbox-event-reason event)
           :policy-summary (copy-list (sandbox-event-policy-summary event))
           :arguments (copy-list (sandbox-event-arguments event))))
    ((typep event '<compaction-event>)
     (list :compaction
           :strategy (compaction-event-strategy event)
           :reason (compaction-event-reason event)
           :start-sequence (compaction-event-start-sequence event)
           :end-sequence (compaction-event-end-sequence event)
           :summary (when (compaction-event-summary event)
                      (%encode-message (compaction-event-summary event)))
           :pruned-sequences (copy-list (compaction-event-pruned-sequences event))
           :artifact-references (copy-list (compaction-event-artifact-references event))
           :metadata (copy-list (compaction-event-metadata event))))
    ((typep event '<artifact-event>)
     (list :artifact
           :artifact-id (artifact-event-artifact-id event)
           :kind (artifact-event-kind event)
           :locator (artifact-event-locator event)
           :media-type (artifact-event-media-type event)
           :size (artifact-event-size event)
           :digest (artifact-event-digest event)
           :source-sequence (artifact-event-source-sequence event)
           :metadata (copy-list (artifact-event-metadata event))))
    ((typep event '<instruction-event>)
     (list :instruction
           :source (instruction-event-source event)
           :digest (instruction-event-digest event)
           :message (%encode-message (instruction-event-message event))
           :truncated-p (instruction-event-truncated-p event)
           :supersedes (copy-list (instruction-event-supersedes event))
           :metadata (copy-list (instruction-event-metadata event))))
    ((typep event '<extension-event>)
     (list :extension
           :kind (extension-event-kind event)
           :data (extension-event-data event)
           :source (extension-event-source event)))
    (t
     (%invalid-data (format nil "Unsupported session event ~S." event)))))

(defun %decode-event-payload (form sequence turn step)
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-data (format nil "Session event payload must be a non-empty list, got ~S."
                           form)))
  (case (first form)
    (:message
     (let ((plist (%require-tag form :message "message event")))
       (make-message-event
        :sequence sequence
        :turn turn
        :step step
        :message (%decode-message (getf plist :message))
        :delivery (getf plist :delivery :normal))))
    (:turn-start
     (make-turn-start-event :sequence sequence :turn turn))
    (:turn-end
     (let ((plist (%require-tag form :turn-end "turn end event")))
       (make-turn-end-event
        :sequence sequence
        :turn turn
        :status (getf plist :status :ok)
        :stop-reason (getf plist :stop-reason)
        :condition (%decode-condition (getf plist :condition)))))
    (:step-start
     (let ((plist (%require-tag form :step-start "step start event")))
       (make-step-start-event
        :sequence sequence
        :turn turn
        :step step
        :kind (getf plist :kind)
        :request (%decode-completion-request (getf plist :request)))))
    (:step-end
     (let ((plist (%require-tag form :step-end "step end event")))
       (make-step-end-event
        :sequence sequence
        :turn turn
        :step step
        :kind (getf plist :kind)
        :status (getf plist :status :ok)
        :condition (%decode-condition (getf plist :condition)))))
    (:tool-schema-snapshot
     (let ((plist (%require-tag form :tool-schema-snapshot
                                "tool schema snapshot event")))
       (make-tool-schema-snapshot-event
        :sequence sequence
        :turn turn
        :step step
        :definitions (mapcar #'%decode-tool-definition
                             (getf plist :definitions)))))
    (:assistant-attempt-start
     (let ((plist (%require-tag form :assistant-attempt-start
                                "assistant attempt start event")))
       (make-assistant-attempt-start-event
        :sequence sequence
        :turn turn
        :step step
        :attempt (getf plist :attempt))))
    (:assistant-attempt-end
     (let ((plist (%require-tag form :assistant-attempt-end
                                "assistant attempt end event")))
       (make-assistant-attempt-end-event
        :sequence sequence
        :turn turn
        :step step
        :attempt (getf plist :attempt)
        :status (getf plist :status :ok)
        :response (%decode-completion-response (getf plist :response))
        :condition (%decode-condition (getf plist :condition)))))
    (:assistant-stream
     (let ((plist (%require-tag form :assistant-stream "assistant stream event")))
       (make-assistant-stream-event
        :sequence sequence
        :turn turn
        :step step
        :attempt (getf plist :attempt)
        :stream-event (%decode-stream-event (getf plist :stream-event)))))
    (:tool-call
     (let ((plist (%require-tag form :tool-call "tool call event")))
       (make-tool-call-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call (%decode-tool-call (getf plist :tool-call)))))
    (:permission
     (let ((plist (%require-tag form :permission "permission event")))
       (make-permission-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call-id (getf plist :tool-call-id)
        :tool-id (getf plist :tool-id)
        :arguments (getf plist :arguments nil)
        :permission-summary (getf plist :permission-summary nil)
        :outcome (getf plist :outcome nil))))
    (:approval
     (let ((plist (%require-tag form :approval "approval event")))
       (make-approval-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call-id (getf plist :tool-call-id)
        :tool-id (getf plist :tool-id)
        :phase (getf plist :phase :requested)
        :approved-p (getf plist :approved-p nil)
        :reason (getf plist :reason)
        :arguments (getf plist :arguments nil))))
    (:tool-intent
     (let ((plist (%require-tag form :tool-intent "tool intent event")))
       (make-tool-intent-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call-id (getf plist :tool-call-id)
        :tool-id (getf plist :tool-id)
        :arguments (getf plist :arguments nil)
        :side-effect-p (getf plist :side-effect-p t))))
    (:tool-result
     (let ((plist (%require-tag form :tool-result "tool result event")))
       (make-tool-result-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call-id (getf plist :tool-call-id)
        :tool-name (getf plist :tool-name)
        :observation (getf plist :observation)
        :status (getf plist :status :ok)
        :outcome (getf plist :outcome :completed)
        :condition (%decode-condition (getf plist :condition)))))
    (:retry
     (let ((plist (%require-tag form :retry "retry event")))
       (make-retry-event
        :sequence sequence
        :turn turn
        :step step
        :attempt (getf plist :attempt)
        :delay (getf plist :delay)
        :condition (%decode-condition (getf plist :condition)))))
    (:interruption
     (let ((plist (%require-tag form :interruption "interruption event")))
       (make-interruption-event
        :sequence sequence
        :turn turn
        :step step
        :kind (getf plist :kind :cancel)
        :reason (getf plist :reason))))
    (:closer
     (let ((plist (%require-tag form :closer "closer event")))
       (make-closer-event
        :sequence sequence
        :turn turn
        :step step
        :target (getf plist :target :log)
        :status (getf plist :status)
        :reason (getf plist :reason))))
    (:tool-guard
     (let ((plist (%require-tag form :tool-guard "tool guard event")))
       (make-tool-guard-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call-id (getf plist :tool-call-id)
        :tool-id (getf plist :tool-id)
        :guard (getf plist :guard)
        :allowed-p (getf plist :allowed-p nil)
        :reason (getf plist :reason)
        :arguments (getf plist :arguments nil))))
    (:sandbox
     (let ((plist (%require-tag form :sandbox "sandbox event")))
       (make-sandbox-event
        :sequence sequence
        :turn turn
        :step step
        :tool-call-id (getf plist :tool-call-id)
        :tool-id (getf plist :tool-id)
        :mode (getf plist :mode)
        :backend-name (getf plist :backend-name)
        :enforcement (getf plist :enforcement nil)
        :allowed-p (getf plist :allowed-p nil)
        :reason (getf plist :reason)
        :policy-summary (getf plist :policy-summary nil)
        :arguments (getf plist :arguments nil))))
    (:compaction
     (let ((plist (%require-tag form :compaction "compaction event")))
       (make-compaction-event
        :sequence sequence
        :turn turn
        :step step
        :strategy (getf plist :strategy :region)
        :reason (getf plist :reason)
        :start-sequence (getf plist :start-sequence)
        :end-sequence (getf plist :end-sequence)
        :summary (when (getf plist :summary)
                      (%decode-message (getf plist :summary)))
        :pruned-sequences (getf plist :pruned-sequences nil)
        :artifact-references (getf plist :artifact-references nil)
        :metadata (getf plist :metadata nil))))
    (:artifact
     (let ((plist (%require-tag form :artifact "artifact event")))
       (make-artifact-event
        :sequence sequence
        :turn turn
        :step step
        :artifact-id (getf plist :artifact-id)
        :kind (getf plist :kind :artifact)
        :locator (getf plist :locator)
        :media-type (getf plist :media-type "text/plain")
        :size (getf plist :size)
        :digest (getf plist :digest)
        :source-sequence (getf plist :source-sequence)
        :metadata (getf plist :metadata nil))))
    (:instruction
     (let ((plist (%require-tag form :instruction "instruction event")))
       (make-instruction-event
        :sequence sequence
        :turn turn
        :step step
        :source (getf plist :source)
        :digest (getf plist :digest)
        :message (%decode-message (getf plist :message))
        :truncated-p (getf plist :truncated-p nil)
        :supersedes (getf plist :supersedes nil)
        :metadata (getf plist :metadata nil))))
    (:extension
     (let ((plist (%require-tag form :extension "extension event")))
       (make-extension-event
        :sequence sequence
        :turn turn
        :step step
        :kind (getf plist :kind)
        :data (getf plist :data nil)
        :source (getf plist :source nil))))
    (otherwise
     (%invalid-data (format nil "Unknown session event payload type ~S." (first form))))))

(defun encode-session-event (event)
  "Encode EVENT as a safe, readably printable S-expression datum."
  (check-type event <session-event>)
  (list :session-event
        :sequence (session-event-sequence event)
        :turn (session-event-turn event)
        :step (session-event-step event)
        :type (session-event-type event)
        :payload (%encode-event-payload event)))

(defun decode-session-event (form)
  "Decode and validate a <SESSION-EVENT> from FORM.

Signals INVALID-SESSION-DATA when FORM is malformed or the event is invalid."
  (handler-case
      (let ((plist (%require-tag form :session-event "session event")))
        (let* ((sequence (getf plist :sequence))
               (turn (getf plist :turn))
               (step (getf plist :step))
               (declared-type (getf plist :type))
               (event (%decode-event-payload (getf plist :payload)
                                             sequence turn step)))
          (unless (eq declared-type (session-event-type event))
            (%invalid-data
             (format nil "Declared event type ~S does not match payload type ~S."
                     declared-type (session-event-type event))))
          event))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data (format nil "Could not decode session event: ~A" condition)))))

(defun encode-session-log (log)
  "Encode LOG as a safe S-expression datum preserving event order and freeze state."
  (check-type log <session-log>)
  (list :lisp-harness-session-log
        :version +session-log-format-version+
        :frozen-p (session-log-frozen-p log)
        :events (mapcar #'encode-session-event (session-log-events log))))

(defun decode-session-log (form)
  "Decode and validate a <SESSION-LOG> from FORM."
  (handler-case
      (let ((plist (%require-tag form :lisp-harness-session-log "session log")))
        (unless (eql (getf plist :version) +session-log-format-version+)
          (%invalid-data
           (format nil "Unsupported session log format version ~S (expected ~D)."
                   (getf plist :version) +session-log-format-version+)))
        (let ((events-form (getf plist :events))
              (frozen-p (getf plist :frozen-p nil)))
          (unless (%proper-list-p events-form)
            (%invalid-data (format nil "Session log :EVENTS must be a list, got ~S."
                                   events-form)))
          (unless (member frozen-p '(t nil))
            (%invalid-data (format nil "Session log :FROZEN-P must be T or NIL, got ~S."
                                   frozen-p)))
          (let ((log (make-session-log
                      :events (mapcar #'decode-session-event events-form)
                      :frozen frozen-p)))
            (session-log-validate log)
            log)))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data (format nil "Could not decode session log data: ~A" condition)))))
