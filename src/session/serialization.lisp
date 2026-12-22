(in-package #:lisp-harness.session)

(defconstant +session-format-version+ 1
  "Version marker for serialized session S-expressions.")

(defun %invalid-data (reason)
  (error 'invalid-session-data :reason reason))

(defun %data-plist-p (form)
  (and (%proper-list-p form) (evenp (length form))))

(defun %require-tag (form expected form-name)
  (unless (and (%proper-list-p form) (not (null form)) (eq (first form) expected))
    (%invalid-data
     (format nil "Expected a ~S form for ~A, got ~S." expected form-name form)))
  (let ((plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-data
       (format nil "~A body must be a property list, got ~S." form-name plist)))
    plist))

;;; Encoding

(defun %encode-tool-call (tool-call)
  (list :tool-call
        :id (tool-call-id tool-call)
        :name (tool-call-name tool-call)
        :arguments (copy-list (tool-call-arguments tool-call))))

(defun %encode-content-block (block)
  (append
   (list (content-block-kind block))
   (cond
     ((typep block '<text-block>)
      (list :text (text-block-text block)))
     ((typep block '<reasoning-block>)
      (list :text (reasoning-block-text block)))
     ((typep block '<image-block>)
      (append (list :uri (image-block-uri block)
                    :media-type (image-block-media-type block)
                    :alt-text (image-block-alt-text block))
              (when (image-block-data block)
                (list :data (image-block-data block)))))
     ((typep block '<file-block>)
      (append (list :uri (file-block-uri block)
                    :media-type (file-block-media-type block)
                    :name (file-block-name block)
                    :size (file-block-size block)
                    :digest (file-block-digest block))
              (when (file-block-data block)
                (list :data (file-block-data block)))))
     ((typep block '<audio-block>)
      (append (list :uri (audio-block-uri block)
                    :media-type (audio-block-media-type block)
                    :format (audio-block-format block)
                    :mode (audio-block-mode block)
                    :transcript (audio-block-transcript block)
                    :duration (audio-block-duration block)
                    :speaker-id (audio-block-speaker-id block))
              (when (audio-block-data block)
                (list :data (audio-block-data block)))))
     ((typep block '<video-block>)
      (list :uri (video-block-uri block)
            :duration (video-block-duration block)
            :frames (mapcar (lambda (frame)
                              (list :video-frame
                                    :timestamp (video-frame-timestamp frame)
                                    :image (%encode-content-block
                                            (video-frame-image frame))
                                    :metadata (video-frame-metadata frame)))
                            (video-block-frames block))))
     ((typep block '<document-block>)
      (append (list :uri (document-block-uri block)
                    :media-type (document-block-media-type block)
                    :filename (document-block-filename block)
                    :size (document-block-size block)
                    :digest (document-block-digest block)
                    :text-extraction (document-block-text-extraction block))
              (when (document-block-data block)
                (list :data (document-block-data block)))))
     ((typep block '<json-block>)
      (list :value (json-block-value block)
            :schema (json-block-schema block)))
     ((typep block '<refusal-block>)
      (list :text (refusal-block-text block)))
     ((typep block '<untrusted-text-block>)
      (list :text (untrusted-text-block-text block)
            :source (untrusted-text-block-source block)))
     ((typep block '<tool-result-block>)
      (let ((content (tool-result-block-content block)))
        (list :tool-call-id (tool-result-block-tool-call-id block)
              :name (tool-result-block-name block)
              :content (if (stringp content)
                           content
                           (mapcar #'%encode-content-block content))
              :is-error (tool-result-block-error-p block)
              :metadata (tool-result-block-metadata block))))
     ((typep block '<tool-call-block>)
      (list :tool-call (%encode-tool-call (tool-call-block-tool-call block))))
     (t
      (%invalid-data (format nil "Unsupported content block ~S." block))))))

(defun %encode-message (message)
  (let ((blocks (message-content-blocks message)))
    (append
     (list :message
           :role (message-role message)
           :content (message-content message)
           :tool-calls (mapcar #'%encode-tool-call (message-tool-calls message))
           :tool-call-id (message-tool-call-id message)
           :tool-name (message-tool-name message))
     (when blocks
       (list :content-blocks (mapcar #'%encode-content-block blocks))))))

(defun %encode-token-usage (usage)
  (when usage
    (list :token-usage
          :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun %encode-tool-parameter (parameter)
  (list :tool-parameter
        :name (tool-parameter-name parameter)
        :type (tool-parameter-type parameter)
        :description (tool-parameter-description parameter)
        :required-p (tool-parameter-required-p parameter)
        :default (tool-parameter-default parameter)
        :default-supplied-p (tool-parameter-default-supplied-p parameter)))

(defun %encode-tool-definition (definition)
  (list :tool-definition
        :id (tool-definition-id definition)
        :description (tool-definition-description definition)
        :parameters (mapcar #'%encode-tool-parameter
                            (tool-definition-parameters definition))
        :output-type (tool-definition-output-type definition)
        :timeout (tool-definition-timeout definition)
        :host-mode (tool-definition-host-mode definition)
        :concurrency-safety (tool-definition-concurrency-safety definition)
        :side-effect-p (tool-definition-side-effect-p definition)))

(defun %encode-completion-request (request)
  (when request
    (list :completion-request
          :model (completion-request-model request)
          :messages (mapcar #'%encode-message (completion-request-messages request))
          :temperature (completion-request-temperature request)
          :max-tokens (completion-request-max-tokens request)
          :tools (mapcar #'%encode-tool-definition (completion-request-tools request)))))

(defun %encode-completion-response (response)
  (when response
    (list :completion-response
          :message (%encode-message (completion-response-message response))
          :finish-reason (completion-response-finish-reason response)
          :model (completion-response-model response)
          :usage (%encode-token-usage (completion-response-usage response)))))

(defun %encode-condition (condition)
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

(defun %encode-step (step)
  (cond
    ((typep step '<model-step>)
     (list :model-step
           :index (agent-step-index step)
           :turn (agent-step-turn step)
           :status (agent-step-status step)
           :condition (%encode-condition (agent-step-condition step))
           :request (%encode-completion-request (model-step-request step))
           :response (%encode-completion-response (model-step-response step))))
    ((typep step '<tool-step>)
     (list :tool-step
           :index (agent-step-index step)
           :turn (agent-step-turn step)
           :status (agent-step-status step)
           :condition (%encode-condition (agent-step-condition step))
           :tool-call (%encode-tool-call (tool-step-tool-call step))
           :arguments (copy-list (tool-step-arguments step))
           :result (tool-step-result step)))
    (t
     (%invalid-data
      (format nil "Unsupported session step ~S." step)))))

(defun %encode-session-data (session)
  (list :lisp-harness-session
        :version +session-format-version+
        :id (session-id session)
        :metadata (session-metadata session)
        :messages (mapcar #'%encode-message (session-messages session))
        :steps (mapcar #'%encode-step (session-steps session))))

;;; Decoding

(defun %decode-tool-call (form)
  (let ((plist (%require-tag form :tool-call "tool call")))
    (make-tool-call :id (getf plist :id)
                    :name (getf plist :name)
                    :arguments (getf plist :arguments nil))))

(defun %decode-content-block (form)
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-data (format nil "Content block must be a non-empty list, got ~S." form)))
  (let ((tag (first form))
        (plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-data (format nil "Content block body must be a property list, got ~S." form)))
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
                                      (%decode-content-block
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
                       (mapcar #'%decode-content-block content))
          :is-error (getf plist :is-error nil)
          :metadata (getf plist :metadata))))
      (:tool-call
       (make-tool-call-block
        :tool-call (%decode-tool-call (getf plist :tool-call))))
      (otherwise
       (%invalid-data (format nil "Unknown content block ~S." form))))))

(defun %decode-message (form)
  (let ((plist (%require-tag form :message "message")))
    (make-message (getf plist :role)
                  (getf plist :content)
                  :content-blocks (mapcar #'%decode-content-block
                                          (getf plist :content-blocks nil))
                  :tool-calls (mapcar #'%decode-tool-call
                                      (getf plist :tool-calls))
                  :tool-call-id (getf plist :tool-call-id)
                  :tool-name (getf plist :tool-name))))

(defun %decode-token-usage (form)
  (when form
    (let ((plist (%require-tag form :token-usage "token usage")))
      (make-token-usage :prompt-tokens (getf plist :prompt-tokens)
                        :completion-tokens (getf plist :completion-tokens)
                        :total-tokens (getf plist :total-tokens)))))

(defun %decode-tool-parameter (form)
  (let* ((plist (%require-tag form :tool-parameter "tool parameter"))
         (supplied (getf plist :default-supplied-p)))
    (unless (member supplied '(t nil))
      (%invalid-data
       (format nil "Tool parameter :DEFAULT-SUPPLIED-P must be T or NIL, got ~S."
               supplied)))
    (apply #'make-tool-parameter
           :name (getf plist :name)
           :type (getf plist :type)
           :description (getf plist :description "")
           :required-p (getf plist :required-p nil)
           (when supplied
             (list :default (getf plist :default))))))

(defun %decode-tool-definition (form)
  (let ((plist (%require-tag form :tool-definition "tool definition")))
    (make-tool-definition
     :id (getf plist :id)
     :description (getf plist :description "")
     :parameters (mapcar #'%decode-tool-parameter
                         (getf plist :parameters))
     :output-type (getf plist :output-type t)
     :timeout (getf plist :timeout)
     :host-mode (getf plist :host-mode :in-process)
     :concurrency-safety (getf plist :concurrency-safety :exclusive)
     :side-effect-p (getf plist :side-effect-p nil))))

(defun %decode-completion-request (form)
  (when form
    (let ((plist (%require-tag form :completion-request "completion request")))
      (make-completion-request
       :model (getf plist :model)
       :messages (mapcar #'%decode-message (getf plist :messages))
       :temperature (getf plist :temperature)
       :max-tokens (getf plist :max-tokens)
       :tools (mapcar #'%decode-tool-definition (getf plist :tools))))))

(defun %decode-completion-response (form)
  (when form
    (let ((plist (%require-tag form :completion-response "completion response")))
      (make-completion-response
       :message (%decode-message (getf plist :message))
       :finish-reason (getf plist :finish-reason :stop)
       :model (getf plist :model)
       :usage (%decode-token-usage (getf plist :usage))))))

(defun %decode-condition (form)
  (when form
    (let ((plist (%require-tag form :condition "condition")))
      (make-session-replayed-condition (getf plist :type-name)
                                       (getf plist :message)
                                       :metadata (getf plist :metadata)))))

(defun %decode-step-index (plist)
  (let ((index (getf plist :index)))
    (unless (and (integerp index) (>= index 0))
      (%invalid-data (format nil "Step index must be a non-negative integer, got ~S." index)))
    index))

(defun %decode-step (form)
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-data (format nil "Session step must be a non-empty list, got ~S." form)))
  (let ((step
          (case (first form)
            (:model-step
             (let* ((plist (%require-tag form :model-step "model step"))
                    (step (make-model-step
                           :turn (getf plist :turn)
                           :request (%decode-completion-request (getf plist :request))
                           :response (%decode-completion-response (getf plist :response))
                           :status (getf plist :status :ok)
                           :condition (%decode-condition (getf plist :condition)))))
               (setf (agent-step-index step) (%decode-step-index plist))
               step))
            (:tool-step
             (let* ((plist (%require-tag form :tool-step "tool step"))
                    (step (make-tool-step
                           :turn (getf plist :turn)
                           :tool-call (%decode-tool-call (getf plist :tool-call))
                           :arguments (getf plist :arguments nil)
                           :result (getf plist :result)
                           :status (getf plist :status :ok)
                           :condition (%decode-condition (getf plist :condition)))))
               (setf (agent-step-index step) (%decode-step-index plist))
               step))
            (otherwise
             (%invalid-data (format nil "Unknown session step type ~S." (first form)))))))
    step))

(defun %decode-session-data (form)
  (handler-case
      (let ((plist (%require-tag form :lisp-harness-session "session")))
        (unless (eql (getf plist :version) +session-format-version+)
          (%invalid-data
           (format nil "Unsupported session format version ~S (expected ~D)."
                   (getf plist :version) +session-format-version+)))
        (let ((messages-form (getf plist :messages))
              (steps-form (getf plist :steps)))
          (unless (%proper-list-p messages-form)
            (%invalid-data (format nil "Session :MESSAGES must be a list, got ~S."
                                   messages-form)))
          (unless (%proper-list-p steps-form)
            (%invalid-data (format nil "Session :STEPS must be a list, got ~S."
                                   steps-form)))
          (make-session :id (getf plist :id)
                        :metadata (getf plist :metadata)
                        :messages (mapcar #'%decode-message messages-form)
                        :steps (mapcar #'%decode-step steps-form))))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data
       (format nil "Could not decode session data: ~A" condition)))))
