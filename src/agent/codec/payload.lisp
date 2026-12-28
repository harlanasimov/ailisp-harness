(in-package #:ailh-agent-codec)

;;; Shared payload codecs for session snapshots and event payloads

(defun %proper-list-p (object)
  (let ((slow object)
        (fast object))
    (loop
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast)
            slow (cdr slow))
      (when (eq slow fast)
        (return nil)))))

(defun %data-plist-p (form)
  (and (%proper-list-p form) (evenp (length form))))

(defun %require-tag (form expected form-name)
  (unless (and (%proper-list-p form) (not (null form)) (eq (first form) expected))
    (%invalid-codec-data
     "Expected a ~S form for ~A, got ~S." expected form-name form))
  (let ((plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-codec-data
       "~A body must be a property list, got ~S." form-name plist))
    plist))

(defun %stream-event-timing-plist (event)
  (append
   (when (stream-event-index event)
     (list :index (stream-event-index event)))
   (when (stream-event-elapsed-seconds event)
     (list :elapsed-seconds (stream-event-elapsed-seconds event)))))

(defun encode-stream-event-data (event)
  "Encode stream EVENT as a safe S-expression datum."
  (append
   (cond
     ((typep event 'stream-start)
      (list :stream-start
            :provider-id (stream-start-provider-id event)
            :model (stream-start-model event)))
     ((typep event 'block-start)
      (list :block-start
            :block-index (block-start-block-index event)
            :block-type (block-start-block-type event)
            :metadata (block-start-metadata event)))
     ((typep event 'block-end)
      (list :block-end
            :block-index (block-end-block-index event)
            :block-type (block-end-block-type event)
            :content-block (let ((block (block-end-content-block event)))
                             (and block (encode-content-block-data block)))))
     ((typep event 'text-delta)
      (append (list :text-delta
                    :text (text-delta-text event))
              (when (text-delta-block-index event)
                (list :block-index (text-delta-block-index event)))))
     ((typep event 'reasoning-delta)
      (list :reasoning-delta
            :text (reasoning-delta-text event)
            :block-index (reasoning-delta-block-index event)))
     ((typep event 'tool-call-delta)
      (list :tool-call-delta
            :block-index (tool-call-delta-block-index event)
            :tool-call-id (tool-call-delta-tool-call-id event)
            :tool-call-name (tool-call-delta-tool-call-name event)
            :arguments-delta (copy-list
                              (tool-call-delta-arguments-delta event))))
     ((typep event 'usage-event)
      (list :usage-event
            :usage (encode-token-usage-data (usage-event-usage event))))
     ((typep event 'stream-finish)
      (append
       (list :stream-finish
             :finish-reason (stream-finish-finish-reason event)
             :usage (encode-token-usage-data (stream-finish-usage event)))
       (when (stream-finish-error event)
         (list :error (encode-condition-data (stream-finish-error event))))))
     (t
      (%invalid-codec-data "Unsupported stream event ~S." event)))
   (%stream-event-timing-plist event)))

(defun decode-stream-event-data (form)
  "Decode stream event FORM into a stream-event instance."
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-codec-data "Stream event must be a non-empty list, got ~S." form))
  (let ((tag (first form))
        (plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-codec-data "Stream event body must be a property list, got ~S." form))
    (let ((timing (list :index (getf plist :index)
                        :elapsed-seconds (getf plist :elapsed-seconds))))
      (case tag
        (:stream-start
         (apply #'make-stream-start
                (append (list :provider-id (getf plist :provider-id)
                              :model (getf plist :model))
                        timing)))
        ((:content-start :block-start)
         (apply #'make-block-start
                (getf plist :block-index)
                (getf plist :block-type)
                (append (list :metadata (getf plist :metadata)) timing)))
        ((:content-end :block-end)
         (apply #'make-block-end
                (getf plist :block-index)
                (getf plist :block-type)
                (append
                 (list :content-block
                       (let ((block (getf plist :content-block)))
                         (and block (decode-content-block-data block))))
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
                (decode-token-usage-data (getf plist :usage))
                timing))
        (:stream-finish
         (apply #'make-stream-finish
                (append
                 (list :finish-reason (getf plist :finish-reason :stop)
                       :usage (decode-token-usage-data (getf plist :usage))
                       :error (decode-condition-data (getf plist :error)))
                 timing)))
        (otherwise
         (%invalid-codec-data "Unknown stream event type ~S." tag))))))

(defun encode-tool-call-data (tool-call)
  "Encode TOOL-CALL as a safe S-expression datum."
  (list :tool-call
        :id (tool-call-id tool-call)
        :name (tool-call-name tool-call)
        :arguments (copy-list (tool-call-arguments tool-call))))

(defun decode-tool-call-data (form)
  "Decode tool call FORM into a TOOL-CALL instance."
  (let ((plist (%require-tag form :tool-call "tool call")))
    (make-tool-call :id (getf plist :id)
                    :name (getf plist :name)
                    :arguments (getf plist :arguments nil))))

(defun encode-content-block-data (block)
  "Encode content BLOCK as a safe S-expression datum."
  (append
   (list (content-block-kind block))
   (cond
     ((typep block 'text-block)
      (list :text (text-block-text block)))
     ((typep block 'reasoning-block)
      (list :text (reasoning-block-text block)))
     ((typep block 'image-block)
      (append (list :uri (image-block-uri block)
                    :media-type (image-block-media-type block)
                    :alt-text (image-block-alt-text block))
              (when (image-block-data block)
                (list :data (image-block-data block)))))
     ((typep block 'file-block)
      (append (list :uri (file-block-uri block)
                    :media-type (file-block-media-type block)
                    :name (file-block-name block)
                    :size (file-block-size block)
                    :digest (file-block-digest block))
              (when (file-block-data block)
                (list :data (file-block-data block)))))
     ((typep block 'audio-block)
      (append (list :uri (audio-block-uri block)
                    :media-type (audio-block-media-type block)
                    :format (audio-block-format block)
                    :mode (audio-block-mode block)
                    :transcript (audio-block-transcript block)
                    :duration (audio-block-duration block)
                    :speaker-id (audio-block-speaker-id block))
              (when (audio-block-data block)
                (list :data (audio-block-data block)))))
     ((typep block 'video-block)
      (list :uri (video-block-uri block)
            :duration (video-block-duration block)
            :frames (mapcar (lambda (frame)
                              (list :video-frame
                                    :timestamp (video-frame-timestamp frame)
                                    :image (encode-content-block-data
                                            (video-frame-image frame))
                                    :metadata (video-frame-metadata frame)))
                            (video-block-frames block))))
     ((typep block 'document-block)
      (append (list :uri (document-block-uri block)
                    :media-type (document-block-media-type block)
                    :filename (document-block-filename block)
                    :size (document-block-size block)
                    :digest (document-block-digest block)
                    :text-extraction (document-block-text-extraction block))
              (when (document-block-data block)
                (list :data (document-block-data block)))))
     ((typep block 'json-block)
      (list :value (json-block-value block)
            :schema (json-block-schema block)))
     ((typep block 'refusal-block)
      (list :text (refusal-block-text block)))
     ((typep block 'untrusted-text-block)
      (list :text (untrusted-text-block-text block)
            :source (untrusted-text-block-source block)))
     ((typep block 'tool-result-block)
      (let ((content (tool-result-block-content block)))
        (list :tool-call-id (tool-result-block-tool-call-id block)
              :name (tool-result-block-name block)
              :content (if (stringp content)
                           content
                           (mapcar #'encode-content-block-data content))
              :is-error (tool-result-block-error-p block)
              :metadata (tool-result-block-metadata block))))
     ((typep block 'tool-call-block)
      (list :tool-call (encode-tool-call-data (tool-call-block-tool-call block))))
     (t
      (%invalid-codec-data "Unsupported content block ~S." block)))))

(defun decode-content-block-data (form)
  "Decode content block FORM into a content-block instance."
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-codec-data "Content block must be a non-empty list, got ~S." form))
  (let ((tag (first form))
        (plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-codec-data "Content block body must be a property list, got ~S." form))
    (case tag
      (:text (make-text-block (getf plist :text)))
      (:reasoning (make-reasoning-block (getf plist :text)))
      (:image (make-image-block (getf plist :uri)
                                :media-type (getf plist :media-type)
                                :alt-text (getf plist :alt-text)
                                :data (getf plist :data)))
      (:file (make-file-block (getf plist :uri)
                              :media-type (getf plist :media-type)
                              :name (getf plist :name)
                              :size (getf plist :size)
                              :digest (getf plist :digest)
                              :data (getf plist :data)))
      (:audio (make-audio-block (getf plist :uri)
                                :media-type (getf plist :media-type)
                                :format (getf plist :format)
                                :mode (getf plist :mode :input)
                                :transcript (getf plist :transcript)
                                :duration (getf plist :duration)
                                :speaker-id (getf plist :speaker-id)
                                :data (getf plist :data)))
      (:video
       (make-video-block
        (mapcar (lambda (frame-form)
                  (let ((frame-plist
                          (%require-tag frame-form :video-frame "video frame")))
                    (make-video-frame (getf frame-plist :timestamp)
                                      (decode-content-block-data
                                       (getf frame-plist :image))
                                      :metadata (getf frame-plist :metadata))))
                (getf plist :frames))
        :duration (getf plist :duration)
        :uri (getf plist :uri)))
      (:document (make-document-block (getf plist :uri)
                                     :media-type (getf plist :media-type)
                                     :filename (getf plist :filename)
                                     :size (getf plist :size)
                                     :digest (getf plist :digest)
                                     :text-extraction (getf plist :text-extraction)
                                     :data (getf plist :data)))
      (:json (make-json-block (getf plist :value)
                              :schema (getf plist :schema)))
      (:refusal (make-refusal-block (getf plist :text)))
      (:untrusted-text (make-untrusted-text-block (getf plist :text)
                                                  :source (getf plist :source)))
      (:tool-result
       (let ((content (getf plist :content)))
         (make-tool-result-block
          :tool-call-id (getf plist :tool-call-id)
          :name (getf plist :name)
          :content (if (stringp content)
                       content
                       (mapcar #'decode-content-block-data content))
          :is-error (getf plist :is-error nil)
          :metadata (getf plist :metadata))))
      (:tool-call
       (make-tool-call-block
        :tool-call (decode-tool-call-data (getf plist :tool-call))))
      (otherwise
       (%invalid-codec-data "Unknown content block ~S." form)))))

(defun encode-message-data (message)
  "Encode MESSAGE as a safe S-expression datum."
  (let ((blocks (message-content-blocks message)))
    (append
     (list :message
           :role (message-role message)
           :content (message-content message)
           :tool-calls (mapcar #'encode-tool-call-data (message-tool-calls message))
           :tool-call-id (message-tool-call-id message)
           :tool-name (message-tool-name message))
     (when blocks
       (list :content-blocks (mapcar #'encode-content-block-data blocks))))))

(defun decode-message-data (form)
  "Decode message FORM into a MESSAGE instance."
  (let ((plist (%require-tag form :message "message")))
    (make-message (getf plist :role)
                  (getf plist :content)
                  :content-blocks (mapcar #'decode-content-block-data
                                          (getf plist :content-blocks nil))
                  :tool-calls (mapcar #'decode-tool-call-data
                                      (getf plist :tool-calls))
                  :tool-call-id (getf plist :tool-call-id)
                  :tool-name (getf plist :tool-name))))

(defun encode-token-usage-data (usage)
  "Encode token USAGE as a safe S-expression datum."
  (when usage
    (list :token-usage
          :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun decode-token-usage-data (form)
  "Decode token usage FORM into a TOKEN-USAGE instance."
  (when form
    (let ((plist (%require-tag form :token-usage "token usage")))
      (make-token-usage :prompt-tokens (getf plist :prompt-tokens)
                        :completion-tokens (getf plist :completion-tokens)
                        :total-tokens (getf plist :total-tokens)))))

(defun %encode-tool-parameter-data (parameter)
  (list :tool-parameter
        :name (tool-parameter-name parameter)
        :type (tool-parameter-type parameter)
        :description (tool-parameter-description parameter)
        :required-p (tool-parameter-required-p parameter)
        :default (tool-parameter-default parameter)
        :default-supplied-p (tool-parameter-default-supplied-p parameter)))

(defun encode-tool-definition-data (definition)
  "Encode tool DEFINITION as a safe S-expression datum."
  (list :tool-definition
        :id (tool-definition-id definition)
        :description (tool-definition-description definition)
        :parameters (mapcar #'%encode-tool-parameter-data
                            (tool-definition-parameters definition))
        :output-type (tool-definition-output-type definition)
        :timeout (tool-definition-timeout definition)
        :host-mode (tool-definition-host-mode definition)
        :concurrency-safety (tool-definition-concurrency-safety definition)
        :side-effect-p (tool-definition-side-effect-p definition)))

(defun %decode-tool-parameter-data (form)
  (let* ((plist (%require-tag form :tool-parameter "tool parameter"))
         (supplied (getf plist :default-supplied-p)))
    (unless (member supplied '(t nil))
      (%invalid-codec-data
       "Tool parameter :DEFAULT-SUPPLIED-P must be T or NIL, got ~S." supplied))
    (apply #'make-tool-parameter
           :name (getf plist :name)
           :type (getf plist :type)
           :description (getf plist :description "")
           :required-p (getf plist :required-p nil)
           (when supplied
             (list :default (getf plist :default))))))

(defun decode-tool-definition-data (form)
  "Decode tool definition FORM into a TOOL-DEFINITION instance."
  (let ((plist (%require-tag form :tool-definition "tool definition")))
    (make-tool-definition
     :id (getf plist :id)
     :description (getf plist :description "")
     :parameters (mapcar #'%decode-tool-parameter-data
                         (getf plist :parameters))
     :output-type (getf plist :output-type t)
     :timeout (getf plist :timeout)
     :host-mode (getf plist :host-mode :in-process)
     :concurrency-safety (getf plist :concurrency-safety :exclusive)
     :side-effect-p (getf plist :side-effect-p nil))))

(defun encode-completion-request-data (request)
  "Encode completion REQUEST as a safe S-expression datum."
  (when request
    (list :completion-request
          :model (completion-request-model request)
          :messages (mapcar #'encode-message-data
                            (completion-request-messages request))
          :temperature (completion-request-temperature request)
          :max-tokens (completion-request-max-tokens request)
          :tools (mapcar #'encode-tool-definition-data
                         (completion-request-tools request)))))

(defun decode-completion-request-data (form)
  "Decode completion request FORM into a COMPLETION-REQUEST instance."
  (when form
    (let ((plist (%require-tag form :completion-request "completion request")))
      (make-completion-request
       :model (getf plist :model)
       :messages (mapcar #'decode-message-data (getf plist :messages))
       :temperature (getf plist :temperature)
       :max-tokens (getf plist :max-tokens)
       :tools (mapcar #'decode-tool-definition-data (getf plist :tools))))))

(defun encode-completion-response-data (response)
  "Encode completion RESPONSE as a safe S-expression datum."
  (when response
    (list :completion-response
          :message (encode-message-data (completion-response-message response))
          :finish-reason (completion-response-finish-reason response)
          :model (completion-response-model response)
          :usage (encode-token-usage-data (completion-response-usage response)))))

(defun decode-completion-response-data (form)
  "Decode completion response FORM into a COMPLETION-RESPONSE instance."
  (when form
    (let ((plist (%require-tag form :completion-response "completion response")))
      (make-completion-response
       :message (decode-message-data (getf plist :message))
       :finish-reason (getf plist :finish-reason :stop)
       :model (getf plist :model)
       :usage (decode-token-usage-data (getf plist :usage))))))

(defun encode-condition-data (condition)
  "Encode CONDITION as a safe S-expression datum."
  (when condition
    (let ((metadata
            (when (typep condition 'provider-error)
              (list :provider-id (provider-error-provider-id condition)
                    :kind (provider-error-kind condition)
                    :code (provider-error-code condition)
                    :request-id (provider-error-request-id condition)
                    :status-code (provider-error-status-code condition)
                    :retry-after
                    (and (typep condition 'provider-rate-limit-error)
                         (provider-rate-limit-error-retry-after condition))))))
      (append
       (list :condition
             :type-name (prin1-to-string (type-of condition))
             :message (princ-to-string condition))
       (when metadata (list :metadata metadata))))))

(defun decode-condition-data (form)
  "Decode condition FORM into a SESSION-REPLAYED-CONDITION instance."
  (when form
    (let ((plist (%require-tag form :condition "condition")))
      (let ((type-name (getf plist :type-name))
            (message (getf plist :message))
            (metadata (getf plist :metadata)))
        (unless (and (stringp type-name) (plusp (length type-name)))
          (%invalid-codec-data
           "Replayed condition type name must be a non-empty string, got ~S." type-name))
        (unless (stringp message)
          (%invalid-codec-data
           "Replayed condition message must be a string, got ~S." message))
        (unless (or (null metadata)
                    (and (%proper-list-p metadata) (evenp (length metadata))))
          (%invalid-codec-data
           "Replayed condition metadata must be NIL or a property list, got ~S." metadata))
        (make-instance 'session-replayed-condition
                       :type-name type-name
                       :message message
                       :metadata (copy-list metadata))))))
