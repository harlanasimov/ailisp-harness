(in-package #:ailh-agent-codec)

(defconstant +session-log-format-version+ 1
  "Version marker for serialized session event logs.")

;;; Registered session event payload codecs

(defun %encode-message-event (event)
  (list :message
        :message (encode-message-data (message-event-message event))
        :delivery (message-event-delivery event)))

(defun %encode-turn-start-event (event)
  (declare (ignore event))
  (list :turn-start))

(defun %encode-turn-end-event (event)
  (list :turn-end
        :status (turn-end-event-status event)
        :stop-reason (turn-end-event-stop-reason event)
        :condition (encode-condition-data (turn-end-event-condition event))))

(defun %encode-step-start-event (event)
  (list :step-start
        :kind (step-start-event-kind event)
        :request (encode-completion-request-data
                  (step-start-event-request event))))

(defun %encode-step-end-event (event)
  (list :step-end
        :kind (step-end-event-kind event)
        :status (step-end-event-status event)
        :condition (encode-condition-data (step-end-event-condition event))))

(defun %encode-tool-schema-snapshot-event (event)
  (list :tool-schema-snapshot
        :definitions (mapcar #'encode-tool-definition-data
                             (tool-schema-snapshot-event-definitions event))))

(defun %encode-assistant-attempt-start-event (event)
  (list :assistant-attempt-start
        :attempt (assistant-attempt-start-event-attempt event)))

(defun %encode-assistant-attempt-end-event (event)
  (list :assistant-attempt-end
        :attempt (assistant-attempt-end-event-attempt event)
        :status (assistant-attempt-end-event-status event)
        :response (encode-completion-response-data
                   (assistant-attempt-end-event-response event))
        :condition (encode-condition-data
                    (assistant-attempt-end-event-condition event))))

(defun %encode-assistant-stream-event (event)
  (list :assistant-stream
        :attempt (assistant-stream-event-attempt event)
        :stream-event (encode-stream-event-data
                       (assistant-stream-event-stream-event event))))

(defun %encode-tool-call-event (event)
  (list :tool-call
        :tool-call (encode-tool-call-data (tool-call-event-tool-call event))))

(defun %encode-permission-event (event)
  (list :permission
        :tool-call-id (permission-event-tool-call-id event)
        :tool-id (permission-event-tool-id event)
        :arguments (copy-list (permission-event-arguments event))
        :permission-summary (copy-list (permission-event-permission-summary event))
        :outcome (permission-event-outcome event)))

(defun %encode-approval-event (event)
  (list :approval
        :tool-call-id (approval-event-tool-call-id event)
        :tool-id (approval-event-tool-id event)
        :phase (approval-event-phase event)
        :approved-p (approval-event-approved-p event)
        :reason (approval-event-reason event)
        :arguments (copy-list (approval-event-arguments event))))

(defun %encode-tool-intent-event (event)
  (list :tool-intent
        :tool-call-id (tool-intent-event-tool-call-id event)
        :tool-id (tool-intent-event-tool-id event)
        :arguments (copy-list (tool-intent-event-arguments event))
        :side-effect-p (tool-intent-event-side-effect-p event)))

(defun %encode-tool-result-event (event)
  (list :tool-result
        :tool-call-id (tool-result-event-tool-call-id event)
        :tool-name (tool-result-event-tool-name event)
        :observation (tool-result-event-observation event)
        :status (tool-result-event-status event)
        :outcome (tool-result-event-outcome event)
        :condition (encode-condition-data (tool-result-event-condition event))))

(defun %encode-retry-event (event)
  (list :retry
        :attempt (retry-event-attempt event)
        :delay (retry-event-delay event)
        :condition (encode-condition-data (retry-event-condition event))))

(defun %encode-interruption-event (event)
  (list :interruption
        :kind (interruption-event-kind event)
        :reason (interruption-event-reason event)))

(defun %encode-closer-event (event)
  (list :closer
        :target (closer-event-target event)
        :status (closer-event-status event)
        :reason (closer-event-reason event)))

(defun %encode-tool-guard-event (event)
  (list :tool-guard
        :tool-call-id (tool-guard-event-tool-call-id event)
        :tool-id (tool-guard-event-tool-id event)
        :guard (tool-guard-event-guard event)
        :allowed-p (tool-guard-event-allowed-p event)
        :reason (tool-guard-event-reason event)
        :arguments (copy-list (tool-guard-event-arguments event))))

(defun %encode-sandbox-event (event)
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

(defun %encode-compaction-event (event)
  (list :compaction
        :strategy (compaction-event-strategy event)
        :reason (compaction-event-reason event)
        :start-sequence (compaction-event-start-sequence event)
        :end-sequence (compaction-event-end-sequence event)
        :summary (when (compaction-event-summary event)
                   (encode-message-data (compaction-event-summary event)))
        :pruned-sequences (copy-list (compaction-event-pruned-sequences event))
        :artifact-references (copy-list (compaction-event-artifact-references event))
        :metadata (copy-list (compaction-event-metadata event))))

(defun %encode-artifact-event (event)
  (list :artifact
        :artifact-id (artifact-event-artifact-id event)
        :kind (artifact-event-kind event)
        :locator (artifact-event-locator event)
        :media-type (artifact-event-media-type event)
        :size (artifact-event-size event)
        :digest (artifact-event-digest event)
        :source-sequence (artifact-event-source-sequence event)
        :metadata (copy-list (artifact-event-metadata event))))

(defun %encode-instruction-event (event)
  (list :instruction
        :source (instruction-event-source event)
        :digest (instruction-event-digest event)
        :message (encode-message-data (instruction-event-message event))
        :truncated-p (instruction-event-truncated-p event)
        :supersedes (copy-list (instruction-event-supersedes event))
        :metadata (copy-list (instruction-event-metadata event))))

(defun %encode-extension-event (event)
  (list :extension
        :kind (extension-event-kind event)
        :data (extension-event-data event)
        :source (extension-event-source event)))

(defun %decode-message-event (form sequence turn step)
  (let ((plist (%require-tag form :message "message event")))
    (make-message-event
     :sequence sequence
     :turn turn
     :step step
     :message (decode-message-data (getf plist :message))
     :delivery (getf plist :delivery :normal))))

(defun %decode-turn-start-event (form sequence turn step)
  (declare (ignore step))
  (%require-tag form :turn-start "turn start event")
  (make-turn-start-event :sequence sequence :turn turn))

(defun %decode-turn-end-event (form sequence turn step)
  (declare (ignore step))
  (let ((plist (%require-tag form :turn-end "turn end event")))
    (make-turn-end-event
     :sequence sequence
     :turn turn
     :status (getf plist :status :ok)
     :stop-reason (getf plist :stop-reason)
     :condition (decode-condition-data (getf plist :condition)))))

(defun %decode-step-start-event (form sequence turn step)
  (let ((plist (%require-tag form :step-start "step start event")))
    (make-step-start-event
     :sequence sequence
     :turn turn
     :step step
     :kind (getf plist :kind)
     :request (decode-completion-request-data
               (getf plist :request)))))

(defun %decode-step-end-event (form sequence turn step)
  (let ((plist (%require-tag form :step-end "step end event")))
    (make-step-end-event
     :sequence sequence
     :turn turn
     :step step
     :kind (getf plist :kind)
     :status (getf plist :status :ok)
     :condition (decode-condition-data (getf plist :condition)))))

(defun %decode-tool-schema-snapshot-event (form sequence turn step)
  (let ((plist (%require-tag form :tool-schema-snapshot
                             "tool schema snapshot event")))
    (make-tool-schema-snapshot-event
     :sequence sequence
     :turn turn
     :step step
     :definitions (mapcar #'decode-tool-definition-data
                          (getf plist :definitions)))))

(defun %decode-assistant-attempt-start-event (form sequence turn step)
  (let ((plist (%require-tag form :assistant-attempt-start
                             "assistant attempt start event")))
    (make-assistant-attempt-start-event
     :sequence sequence
     :turn turn
     :step step
     :attempt (getf plist :attempt))))

(defun %decode-assistant-attempt-end-event (form sequence turn step)
  (let ((plist (%require-tag form :assistant-attempt-end
                             "assistant attempt end event")))
    (make-assistant-attempt-end-event
     :sequence sequence
     :turn turn
     :step step
     :attempt (getf plist :attempt)
     :status (getf plist :status :ok)
     :response (decode-completion-response-data (getf plist :response))
     :condition (decode-condition-data (getf plist :condition)))))

(defun %decode-assistant-stream-event (form sequence turn step)
  (let ((plist (%require-tag form :assistant-stream "assistant stream event")))
    (make-assistant-stream-event
     :sequence sequence
     :turn turn
     :step step
     :attempt (getf plist :attempt)
     :stream-event (decode-stream-event-data (getf plist :stream-event)))))

(defun %decode-tool-call-event (form sequence turn step)
  (let ((plist (%require-tag form :tool-call "tool call event")))
    (make-tool-call-event
     :sequence sequence
     :turn turn
     :step step
     :tool-call (decode-tool-call-data (getf plist :tool-call)))))

(defun %decode-permission-event (form sequence turn step)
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

(defun %decode-approval-event (form sequence turn step)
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

(defun %decode-tool-intent-event (form sequence turn step)
  (let ((plist (%require-tag form :tool-intent "tool intent event")))
    (make-tool-intent-event
     :sequence sequence
     :turn turn
     :step step
     :tool-call-id (getf plist :tool-call-id)
     :tool-id (getf plist :tool-id)
     :arguments (getf plist :arguments nil)
     :side-effect-p (getf plist :side-effect-p t))))

(defun %decode-tool-result-event (form sequence turn step)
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
     :condition (decode-condition-data (getf plist :condition)))))

(defun %decode-retry-event (form sequence turn step)
  (let ((plist (%require-tag form :retry "retry event")))
    (make-retry-event
     :sequence sequence
     :turn turn
     :step step
     :attempt (getf plist :attempt)
     :delay (getf plist :delay)
     :condition (decode-condition-data (getf plist :condition)))))

(defun %decode-interruption-event (form sequence turn step)
  (let ((plist (%require-tag form :interruption "interruption event")))
    (make-interruption-event
     :sequence sequence
     :turn turn
     :step step
     :kind (getf plist :kind :cancel)
     :reason (getf plist :reason))))

(defun %decode-closer-event (form sequence turn step)
  (let ((plist (%require-tag form :closer "closer event")))
    (make-closer-event
     :sequence sequence
     :turn turn
     :step step
     :target (getf plist :target :log)
     :status (getf plist :status)
     :reason (getf plist :reason))))

(defun %decode-tool-guard-event (form sequence turn step)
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

(defun %decode-sandbox-event (form sequence turn step)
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

(defun %decode-compaction-event (form sequence turn step)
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
                (decode-message-data (getf plist :summary)))
     :pruned-sequences (getf plist :pruned-sequences nil)
     :artifact-references (getf plist :artifact-references nil)
     :metadata (getf plist :metadata nil))))

(defun %decode-artifact-event (form sequence turn step)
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

(defun %decode-instruction-event (form sequence turn step)
  (let ((plist (%require-tag form :instruction "instruction event")))
    (make-instruction-event
     :sequence sequence
     :turn turn
     :step step
     :source (getf plist :source)
     :digest (getf plist :digest)
     :message (decode-message-data (getf plist :message))
     :truncated-p (getf plist :truncated-p nil)
     :supersedes (getf plist :supersedes nil)
     :metadata (getf plist :metadata nil))))

(defun %decode-extension-event (form sequence turn step)
  (let ((plist (%require-tag form :extension "extension event")))
    (make-extension-event
     :sequence sequence
     :turn turn
     :step step
     :kind (getf plist :kind)
     :data (getf plist :data nil)
     :source (getf plist :source nil))))

(defun %register-session-event-type (registry type encoder decoder
                                     &key (version 1) class-name metadata
                                       payload-schema)
  (register-event-type registry
                       :type type
                       :version version
                       :class-name class-name
                       :encoder encoder
                       :decoder decoder
                       :payload-schema payload-schema
                       :metadata (append (list :category :session-event
                                               :owner :agent)
                                         metadata)
                       :replace t))

(defun register-session-event-codecs (&optional (registry (current-event-registry)))
  "Register built-in session event descriptors and codecs in REGISTRY."
  (%register-session-event-type registry :message
                                #'%encode-message-event #'%decode-message-event
                                :class-name 'message-event)
  (%register-session-event-type registry :turn-start
                                #'%encode-turn-start-event #'%decode-turn-start-event
                                :class-name 'turn-start-event)
  (%register-session-event-type registry :turn-end
                                #'%encode-turn-end-event #'%decode-turn-end-event
                                :class-name 'turn-end-event)
  (%register-session-event-type registry :step-start
                                #'%encode-step-start-event #'%decode-step-start-event
                                :class-name 'step-start-event)
  (%register-session-event-type registry :step-end
                                #'%encode-step-end-event #'%decode-step-end-event
                                :class-name 'step-end-event)
  (%register-session-event-type registry :tool-schema-snapshot
                                #'%encode-tool-schema-snapshot-event
                                #'%decode-tool-schema-snapshot-event
                                :class-name 'tool-schema-snapshot-event)
  (%register-session-event-type registry :assistant-attempt-start
                                #'%encode-assistant-attempt-start-event
                                #'%decode-assistant-attempt-start-event
                                :class-name 'assistant-attempt-start-event)
  (%register-session-event-type registry :assistant-attempt-end
                                #'%encode-assistant-attempt-end-event
                                #'%decode-assistant-attempt-end-event
                                :class-name 'assistant-attempt-end-event)
  (%register-session-event-type registry :assistant-stream
                                #'%encode-assistant-stream-event
                                #'%decode-assistant-stream-event
                                :class-name 'assistant-stream-event)
  (%register-session-event-type registry :tool-call
                                #'%encode-tool-call-event #'%decode-tool-call-event
                                :class-name 'tool-call-event)
  (%register-session-event-type registry :permission
                                #'%encode-permission-event #'%decode-permission-event
                                :class-name 'permission-event
                                :payload-schema
                                '(:plist :tag :permission :allow-unknown-p t
                                  :fields ((:tool-call-id :string :required-p t)
                                           (:tool-id :symbol :required-p t)
                                           (:arguments :list :required-p t)
                                           (:permission-summary :list :required-p t)
                                           (:outcome (:enum :allowed :denied nil)
                                                     :required-p t)))
                                :metadata '(:key-event-p t))
  (%register-session-event-type registry :approval
                                #'%encode-approval-event #'%decode-approval-event
                                :class-name 'approval-event
                                :payload-schema
                                '(:plist :tag :approval :allow-unknown-p t
                                  :fields ((:tool-call-id :string :required-p t)
                                           (:tool-id :symbol :required-p t)
                                           (:phase :keyword :required-p t)
                                           (:approved-p :boolean :required-p t)
                                           (:reason (:or :string :null) :required-p t)
                                           (:arguments :list :required-p t)))
                                :metadata '(:key-event-p t))
  (%register-session-event-type registry :tool-intent
                                #'%encode-tool-intent-event #'%decode-tool-intent-event
                                :class-name 'tool-intent-event
                                :payload-schema
                                '(:plist :tag :tool-intent :allow-unknown-p t
                                  :fields ((:tool-call-id :string :required-p t)
                                           (:tool-id :symbol :required-p t)
                                           (:arguments :list :required-p t)
                                           (:side-effect-p :boolean :required-p t)))
                                :metadata '(:key-event-p t))
  (%register-session-event-type registry :tool-result
                                #'%encode-tool-result-event #'%decode-tool-result-event
                                :class-name 'tool-result-event
                                :payload-schema
                                '(:plist :tag :tool-result :allow-unknown-p t
                                  :fields ((:tool-call-id :string :required-p t)
                                           (:tool-name :symbol :required-p t)
                                           (:observation :string :required-p t)
                                           (:status :keyword :required-p t)
                                           (:outcome :keyword :required-p t)
                                           (:condition :any :required-p t)))
                                :metadata '(:key-event-p t))
  (%register-session-event-type registry :retry
                                #'%encode-retry-event #'%decode-retry-event
                                :class-name 'retry-event)
  (%register-session-event-type registry :interruption
                                #'%encode-interruption-event
                                #'%decode-interruption-event
                                :class-name 'interruption-event)
  (%register-session-event-type registry :closer
                                #'%encode-closer-event #'%decode-closer-event
                                :class-name 'closer-event)
  (%register-session-event-type registry :tool-guard
                                #'%encode-tool-guard-event #'%decode-tool-guard-event
                                :class-name 'tool-guard-event
                                :payload-schema
                                '(:plist :tag :tool-guard :allow-unknown-p t
                                  :fields ((:tool-call-id :string :required-p t)
                                           (:tool-id :symbol :required-p t)
                                           (:guard (:or :symbol :string) :required-p t)
                                           (:allowed-p :boolean :required-p t)
                                           (:reason (:or :string :null) :required-p t)
                                           (:arguments :list :required-p t)))
                                :metadata '(:key-event-p t))
  (%register-session-event-type registry :sandbox
                                #'%encode-sandbox-event #'%decode-sandbox-event
                                :class-name 'sandbox-event
                                :payload-schema
                                '(:plist :tag :sandbox :allow-unknown-p t
                                  :fields ((:tool-call-id :string :required-p t)
                                           (:tool-id :symbol :required-p t)
                                           (:mode :keyword :required-p t)
                                           (:backend-name (:or :symbol :string :null)
                                                          :required-p t)
                                           (:enforcement :list :required-p t)
                                           (:allowed-p :boolean :required-p t)
                                           (:reason (:or :string :null) :required-p t)
                                           (:policy-summary :list :required-p t)
                                           (:arguments :list :required-p t)))
                                :metadata '(:key-event-p t))
  (%register-session-event-type registry :compaction
                                #'%encode-compaction-event #'%decode-compaction-event
                                :class-name 'compaction-event)
  (%register-session-event-type registry :artifact
                                #'%encode-artifact-event #'%decode-artifact-event
                                :class-name 'artifact-event)
  (%register-session-event-type registry :instruction
                                #'%encode-instruction-event
                                #'%decode-instruction-event
                                :class-name 'instruction-event)
  (%register-session-event-type registry :extension
                                #'%encode-extension-event #'%decode-extension-event
                                :class-name 'extension-event)
  registry)

(register-session-event-codecs (current-event-registry))

(defun %encode-event-payload (event &optional (registry (current-event-registry)))
  (encode-event-payload registry (session-event-type event) event))

(defun %decode-event-payload (form sequence turn step version
                              &optional (registry (current-event-registry)))
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-codec-data "Session event payload must be a non-empty list, got ~S."
                         form))
  (let ((type (first form)))
    (handler-case
        (decode-event-payload registry type form
                              :version version
                              :sequence sequence
                              :turn turn
                              :step step)
      (unknown-event-type ()
        (%invalid-codec-data "Unknown session event payload type ~S." type)))))

(defun encode-session-event-form (event &key (registry (current-event-registry)))
  "Encode EVENT as the compatible session event S-expression form."
  (check-type event session-event)
  (multiple-value-bind (payload version)
      (%encode-event-payload event registry)
    (append
     (list :session-event
           :sequence (session-event-sequence event)
           :turn (session-event-turn event)
           :step (session-event-step event)
           :type (session-event-type event))
     (when (/= version 1)
       (list :version version))
     (when (session-event-trace-id event)
       (list :trace-id (session-event-trace-id event)))
     (when (session-event-span-id event)
       (list :span-id (session-event-span-id event)))
     (when (session-event-correlation-id event)
       (list :correlation-id (session-event-correlation-id event)))
     (list :payload payload))))

(defun decode-session-event-form (form &key (registry (current-event-registry)))
  "Decode FORM into a session event using REGISTRY descriptors and upcasters."
  (let ((plist (%require-tag form :session-event "session event")))
    (let* ((sequence (getf plist :sequence))
           (turn (getf plist :turn))
           (step (getf plist :step))
           (declared-type (getf plist :type))
           (version (getf plist :version 1))
           (event (%decode-event-payload (getf plist :payload)
                                         sequence turn step version registry)))
      (unless (eq declared-type (session-event-type event))
        (%invalid-codec-data
         "Declared event type ~S does not match payload type ~S."
         declared-type (session-event-type event)))
      (dolist (spec (list (list :trace-id #'session-event-trace-id
                                (lambda (value)
                                  (setf (session-event-trace-id event) value)))
                          (list :span-id #'session-event-span-id
                                (lambda (value)
                                  (setf (session-event-span-id event) value)))
                          (list :correlation-id #'session-event-correlation-id
                                (lambda (value)
                                  (setf (session-event-correlation-id event)
                                        value)))))
        (let ((value (getf plist (first spec))))
          (when value
            (unless (and (stringp value) (plusp (length value)))
              (%invalid-codec-data
               "Session event ~S must be a non-empty string, got ~S."
               (first spec) value))
            (funcall (third spec) value))))
      event)))

(defun encode-session-log-form (log &key (registry (current-event-registry)))
  "Encode LOG as the compatible session log S-expression form."
  (check-type log session-log)
  (list :ailisp-harness-session-log
        :version +session-log-format-version+
        :frozen-p (session-log-frozen-p log)
        :events (mapcar (lambda (event)
                          (encode-session-event-form event :registry registry))
                        (session-log-events log))))

(defun decode-session-log-form (form &key (registry (current-event-registry)))
  "Decode FORM into a validated SESSION-LOG using REGISTRY codecs."
  (let ((plist (%require-tag form :ailisp-harness-session-log "session log")))
    (unless (eql (getf plist :version) +session-log-format-version+)
      (%invalid-codec-data
       "Unsupported session log format version ~S (expected ~D)."
       (getf plist :version) +session-log-format-version+))
    (let ((events-form (getf plist :events))
          (frozen-p (getf plist :frozen-p nil)))
      (unless (%proper-list-p events-form)
        (%invalid-codec-data "Session log :EVENTS must be a list, got ~S."
                             events-form))
      (unless (member frozen-p '(t nil))
        (%invalid-codec-data "Session log :FROZEN-P must be T or NIL, got ~S."
                             frozen-p))
      (let ((log (make-session-log
                  :events (mapcar (lambda (event-form)
                                    (decode-session-event-form
                                     event-form :registry registry))
                                  events-form)
                  :frozen frozen-p)))
        (session-log-validate log)
        log))))
