(in-package #:ailh-llm)

;;; Messages

(defun %model-optional-plist-p (value)
  (or (null value)
      (handler-case (and (listp value) (evenp (length value)))
        (error () nil))))

(defclass message ()
  ((id :initarg :id
       :initform nil
       :reader message-id)
   (role :initarg :role
         :reader message-role)
   (content :initarg :content
            :reader message-content)
   (name :initarg :name
         :initform nil
         :reader message-name)
   (content-blocks :initarg :content-blocks
                   :initform nil
                   :reader %message-content-blocks)
   (tool-calls :initarg :tool-calls
               :initform nil
               :reader message-tool-calls)
   (tool-call-id :initarg :tool-call-id
                 :initform nil
                 :reader message-tool-call-id)
   (tool-name :initarg :tool-name
              :initform nil
              :reader message-tool-name)
   (metadata :initarg :metadata
             :initform nil
             :reader %message-metadata)
   (extensions :initarg :extensions
               :initform nil
               :reader %message-extensions))
  (:documentation "One Message IR item with role, content, optional metadata, and extensions.

Assistant messages may carry TOOL-CALLS. Tool result messages may carry
TOOL-CALL-ID and TOOL-NAME correlating the observation with its invocation."))

(defun %content-block-allowed-for-role-p (role block)
  (cond
    ((member role '(:system :developer) :test #'eq) nil)
    ((eq role :assistant) t)
    ((eq role :user)
     (not (or (typep block 'reasoning-block)
              (typep block 'tool-call-block)
              (typep block 'tool-result-block))))
    ((eq role :tool)
     (not (or (typep block 'reasoning-block)
              (typep block 'tool-call-block))))
    (t nil)))

(defmethod initialize-instance :after ((message message) &key)
  (let ((id (message-id message))
        (role (message-role message))
        (content (message-content message))
        (name (message-name message))
        (blocks (%message-content-blocks message))
        (tool-calls (message-tool-calls message))
        (tool-call-id (message-tool-call-id message))
        (tool-name (message-tool-name message))
        (metadata (%message-metadata message))
        (extensions (%message-extensions message)))
    (unless (or (null id)
                (and (stringp id) (plusp (length id))))
      (error 'invalid-llm-message
             :reason (format nil "Message id must be NIL or a non-empty string, got ~S." id)))
    (unless (or (null name) (symbolp name)
                (and (stringp name) (plusp (length name))))
      (error 'invalid-llm-message
             :reason (format nil "Message name must be NIL, a symbol, or a non-empty string, got ~S." name)))
    (unless (%model-optional-plist-p metadata)
      (error 'invalid-llm-message
             :reason (format nil "Message metadata must be NIL or a property list, got ~S." metadata)))
    (unless (%model-optional-plist-p extensions)
      (error 'invalid-llm-message
             :reason (format nil "Message extensions must be NIL or a property list, got ~S." extensions)))
    (unless (member role '(:system :developer :user :assistant :tool) :test #'eq)
      (error 'invalid-llm-message
             :reason (format nil "Invalid role ~S (expected :system, :developer, :user, :assistant, or :tool)."
                             role)))
    (unless (and (listp blocks)
                 (every (lambda (block) (typep block 'content-block)) blocks))
      (error 'invalid-llm-message
             :reason "Message content blocks must be a list of CONTENT-BLOCK instances."))
    (unless (or (stringp content)
                (and (null content) blocks))
      (error 'invalid-llm-message
             :reason (format nil "Content must be a string, got ~S." content)))
    (when (null content)
      (setf content
            (with-output-to-string (output)
              (dolist (block blocks)
                (when (typep block 'text-block)
                  (write-string (text-block-text block) output))))))
    (unless (and (listp tool-calls)
                 (every (lambda (call) (typep call 'tool-call)) tool-calls))
      (error 'invalid-llm-message
             :reason "Message tool calls must be a list of TOOL-CALL instances."))
    (when (and (null tool-calls) blocks)
      (setf tool-calls
            (mapcar #'tool-call-block-tool-call
                    (remove-if-not (lambda (block) (typep block 'tool-call-block))
                                   blocks))))
    (unless (or (null tool-calls) (eq role :assistant))
      (error 'invalid-llm-message
             :reason "Only :assistant messages may carry tool calls."))
    (when blocks
      (when (member role '(:system :developer) :test #'eq)
        (error 'invalid-llm-message
               :reason "System and developer messages may not carry content blocks."))
      (dolist (block blocks)
        (unless (%content-block-allowed-for-role-p role block)
          (error 'invalid-llm-message
                 :reason (format nil "Message role ~S does not allow ~S content blocks."
                                 role (content-block-kind block))))))
    (unless (or (null tool-call-id)
                (and (eq role :tool)
                     (stringp tool-call-id)
                     (plusp (length tool-call-id))))
      (error 'invalid-llm-message
             :reason "Tool call id must be a non-empty string on a :tool message."))
    (unless (or (null tool-name)
                (and (eq role :tool) tool-name (symbolp tool-name)))
      (error 'invalid-llm-message
             :reason "Tool name must be a non-nil symbol on a :tool message."))
    (setf (slot-value message 'content) content
          (slot-value message 'content-blocks) (copy-list blocks)
          (slot-value message 'tool-calls) (copy-list tool-calls)
          (slot-value message 'metadata) (copy-tree metadata)
          (slot-value message 'extensions) (copy-tree extensions))))

(defun message-content-blocks (message)
  "Return a fresh list of MESSAGE's content blocks."
  (check-type message message)
  (copy-list (%message-content-blocks message)))

(defun message-metadata (message)
  "Return a fresh copy of MESSAGE's metadata property list."
  (check-type message message)
  (copy-tree (%message-metadata message)))

(defun message-extensions (message)
  "Return a fresh copy of MESSAGE's provider extension property list."
  (check-type message message)
  (copy-tree (%message-extensions message)))

(defun make-message (role content &key (tool-calls nil) (tool-call-id nil)
                                      (tool-name nil) (content-blocks nil)
                                      id name metadata extensions)
  "Create a MESSAGE with ROLE, CONTENT, and optional blocks/metadata/tool fields.

CONTENT may be NIL when CONTENT-BLOCKS are supplied; text content is then
derived from text blocks. Tool calls are derived from tool-call blocks when no
explicit TOOL-CALLS are supplied."
  (make-instance 'message
                 :id id
                 :role role
                 :content content
                 :name name
                 :content-blocks content-blocks
                 :tool-calls tool-calls
                 :tool-call-id tool-call-id
                 :tool-name tool-name
                 :metadata metadata
                 :extensions extensions))

(defun make-system-message (content &key id name metadata extensions)
  "Create a :system MESSAGE with CONTENT."
  (make-message :system content :id id :name name
                                :metadata metadata :extensions extensions))

(defun make-developer-message (content &key id name metadata extensions)
  "Create a :developer MESSAGE with CONTENT."
  (make-message :developer content :id id :name name
                                   :metadata metadata :extensions extensions))

(defun make-user-message (content &key content-blocks id name metadata extensions)
  "Create a :user MESSAGE with CONTENT and optional content blocks."
  (make-message :user content :id id :name name :content-blocks content-blocks
                              :metadata metadata :extensions extensions))

(defun make-user-message-from-blocks (blocks &key id name metadata extensions)
  "Create a :user MESSAGE from ordered CONTENT-BLOCKS."
  (make-message :user nil :id id :name name :content-blocks blocks
                           :metadata metadata :extensions extensions))

(defun make-assistant-message (content &key (tool-calls nil) content-blocks
                                             id name metadata extensions)
  "Create an :assistant MESSAGE with CONTENT and optional TOOL-CALLS/BLOCKS."
  (make-message :assistant content :id id :name name :tool-calls tool-calls
                                   :content-blocks content-blocks
                                   :metadata metadata :extensions extensions))

(defun make-assistant-message-from-blocks (blocks &key id name metadata extensions)
  "Create an :assistant MESSAGE from ordered content BLOCKS."
  (make-message :assistant nil :id id :name name :content-blocks blocks
                                :metadata metadata :extensions extensions))

(defun make-tool-message (content &key (tool-call-id nil) (tool-name nil)
                                     id name metadata extensions)
  "Create a :tool MESSAGE with CONTENT and optional correlation metadata."
  (make-message :tool content :id id :name name :tool-call-id tool-call-id
                              :tool-name tool-name
                              :metadata metadata :extensions extensions))

;;; Token usage

(defclass token-usage ()
  ((prompt-tokens :initarg :prompt-tokens
                  :initform nil
                  :reader token-usage-prompt-tokens)
   (completion-tokens :initarg :completion-tokens
                      :initform nil
                      :reader token-usage-completion-tokens)
   (total-tokens :initarg :total-tokens
                 :initform nil
                 :reader token-usage-total-tokens)
   (cached-input-tokens :initarg :cached-input-tokens
                        :initform nil
                        :reader token-usage-cached-input-tokens)
   (reasoning-tokens :initarg :reasoning-tokens
                     :initform nil
                     :reader token-usage-reasoning-tokens)
   (audio-input-tokens :initarg :audio-input-tokens
                       :initform nil
                       :reader token-usage-audio-input-tokens)
   (audio-output-tokens :initarg :audio-output-tokens
                        :initform nil
                        :reader token-usage-audio-output-tokens)
   (image-input-tokens :initarg :image-input-tokens
                       :initform nil
                       :reader token-usage-image-input-tokens)
   (estimated-p :initarg :estimated-p
                :initform nil
                :reader token-usage-estimated-p))
  (:documentation "Token accounting attached to responses, streams, and request contexts.

PROMPT-TOKENS/COMPLETION-TOKENS are retained as aliases for the RFC-0006
INPUT-TOKENS/OUTPUT-TOKENS fields. Missing values remain NIL and ESTIMATED-P is
true only for locally estimated usage."))

(defun token-usage-input-tokens (usage)
  "Return USAGE's input (prompt) token count, or NIL when unknown."
  (check-type usage token-usage)
  (token-usage-prompt-tokens usage))

(defun token-usage-output-tokens (usage)
  "Return USAGE's output (completion) token count, or NIL when unknown."
  (check-type usage token-usage)
  (token-usage-completion-tokens usage))

(defun make-token-usage (&key prompt-tokens input-tokens completion-tokens output-tokens
                              (total-tokens nil total-supplied-p)
                              cached-input-tokens reasoning-tokens
                              audio-input-tokens audio-output-tokens
                              image-input-tokens (estimated-p nil))
  "Create a TOKEN-USAGE accepting RFC input/output and legacy prompt/completion keys.

PROMPT-TOKENS/INPUT-TOKENS and COMPLETION-TOKENS/OUTPUT-TOKENS are NIL or
non-negative integers. When TOTAL-TOKENS is not supplied it is computed when
both input and output counts are known. ESTIMATED-P marks locally estimated
usage."
  (let ((effective-input (if (or input-tokens prompt-tokens)
                             (or input-tokens prompt-tokens)
                             nil))
        (effective-output (if (or output-tokens completion-tokens)
                              (or output-tokens completion-tokens)
                              nil)))
    (flet ((check-count (name value)
             (unless (or (null value) (and (integerp value) (>= value 0)))
               (error 'invalid-completion-response
                      :reason (format nil "~A must be NIL or a non-negative integer, got ~S."
                                      name value)))))
      (check-count "Input tokens" effective-input)
      (check-count "Output tokens" effective-output)
      (check-count "Cached input tokens" cached-input-tokens)
      (check-count "Reasoning tokens" reasoning-tokens)
      (check-count "Audio input tokens" audio-input-tokens)
      (check-count "Audio output tokens" audio-output-tokens)
      (check-count "Image input tokens" image-input-tokens)
      (when total-supplied-p
        (check-count "Total tokens" total-tokens))
      (unless (member estimated-p '(t nil))
        (error 'invalid-completion-response
               :reason (format nil "Token usage estimated-p must be T or NIL, got ~S."
                               estimated-p)))
      (let ((total (cond (total-supplied-p total-tokens)
                         ((and (integerp effective-input)
                               (integerp effective-output))
                          (+ effective-input effective-output))
                         (t nil))))
        (make-instance 'token-usage
                       :prompt-tokens effective-input
                       :completion-tokens effective-output
                       :total-tokens total
                       :cached-input-tokens cached-input-tokens
                       :reasoning-tokens reasoning-tokens
                       :audio-input-tokens audio-input-tokens
                       :audio-output-tokens audio-output-tokens
                       :image-input-tokens image-input-tokens
                       :estimated-p estimated-p)))))

;;; Requests

(defparameter +model-tool-choices+
  '(:auto :none :required)
  "Closed set of non-forced RFC-0006 tool-choice values.")

(defparameter +model-modalities+
  '(:text :image :audio :video :document :spatial :structured-json)
  "Closed set of RFC-0006 modality keywords.")

(defparameter +sampling-parameter-keys+
  '(:temperature :top-p :top-k :frequency-penalty :presence-penalty
    :seed :stop-sequences :logprobs :logit-bias)
  "Provider-neutral sampling parameter keys.")

(defparameter +request-limit-keys+
  '(:max-output-tokens :max-input-tokens :timeout :max-retries
    :max-cost :max-tool-calls)
  "Provider-neutral request limit keys.")

(defun %valid-tool-choice-p (choice)
  (or (member choice +model-tool-choices+ :test #'eq)
      (and (consp choice)
           (null (cddr choice))
           (eq (car choice) :tool)
           (let ((name (second choice)))
             (or (and (symbolp name) name)
                 (and (stringp name) (plusp (length name))))))))

(defun %valid-response-format-p (format)
  (or (member format '(:text :json) :test #'eq)
      (and (consp format)
           (null (cddr format))
           (eq (car format) :json-schema)
           (second format))))

(defclass completion-request ()
  ((request-id :initarg :request-id
               :initarg :id
               :initform nil
               :reader completion-request-id)
   (model :initarg :model
          :reader completion-request-model)
   (messages :initarg :messages
             :reader completion-request-messages)
   (tools :initarg :tools
          :initform nil
          :reader completion-request-tools)
   (tool-choice :initarg :tool-choice
                :initform :auto
                :reader completion-request-tool-choice)
   (response-format :initarg :response-format
                    :initform :text
                    :reader completion-request-response-format)
   (sampling :initarg :sampling
             :initform nil
             :reader completion-request-sampling)
   (limits :initarg :limits
           :initform nil
           :reader completion-request-limits)
   (modalities :initarg :modalities
               :initform nil
               :reader completion-request-modalities)
   (temperature :initarg :temperature
                :initform nil
                :reader completion-request-temperature)
   (max-tokens :initarg :max-tokens
               :initform nil
               :reader completion-request-max-tokens)
   (metadata :initarg :metadata
             :initform nil
             :reader completion-request-metadata)
   (extensions :initarg :extensions
               :initform nil
               :reader completion-request-extensions))
  (:documentation "Provider-independent RFC-0006 Model Request.

TOOLS is an optional list of TOOL-DEFINITION metadata objects made available
to the model. SAMPLING/LIMITS/METADATA/EXTENSIONS accept provider-neutral
property lists; TEMPERATURE/MAX-TOKENS remain the convenience fields used by
existing callers."))

(defclass model-request (completion-request)
  ()
  (:documentation "RFC-0006 canonical MODEL-REQUEST class (subclass of COMPLETION-REQUEST)."))

(defmethod initialize-instance :after ((request completion-request) &key)
  (let ((request-id (completion-request-id request))
        (model (completion-request-model request))
        (messages (completion-request-messages request))
        (tools (completion-request-tools request))
        (tool-choice (completion-request-tool-choice request))
        (response-format (completion-request-response-format request))
        (sampling (completion-request-sampling request))
        (limits (completion-request-limits request))
        (modalities (completion-request-modalities request))
        (temperature (completion-request-temperature request))
        (max-tokens (completion-request-max-tokens request))
        (metadata (completion-request-metadata request))
        (extensions (completion-request-extensions request)))
    (unless (or (null request-id)
                (and (stringp request-id) (plusp (length request-id))))
      (error 'invalid-completion-request
             :reason (format nil "Request id must be NIL or a non-empty string, got ~S."
                             request-id)))
    (unless (and (stringp model) (plusp (length model)))
      (error 'invalid-completion-request
             :reason (format nil "Model must be a non-empty string, got ~S." model)))
    (unless (and (listp messages)
                 (not (null messages))
                 (every (lambda (message) (typep message 'message)) messages))
      (error 'invalid-completion-request
             :reason "Messages must be a non-empty list of MESSAGE instances."))
    (unless (and (listp tools)
                 (every (lambda (tool) (typep tool 'tool-definition)) tools))
      (error 'invalid-completion-request
             :reason "Tools must be a list of TOOL-DEFINITION instances."))
    (unless (%valid-tool-choice-p tool-choice)
      (error 'invalid-completion-request
             :reason (format nil "Tool choice must be :AUTO, :NONE, :REQUIRED, or (:TOOL name), got ~S."
                             tool-choice)))
    (unless (%valid-response-format-p response-format)
      (error 'invalid-completion-request
             :reason (format nil "Response format must be :TEXT, :JSON, or (:JSON-SCHEMA schema), got ~S."
                             response-format)))
    (unless (%model-optional-plist-p sampling)
      (error 'invalid-completion-request
             :reason (format nil "Sampling must be NIL or a property list, got ~S." sampling)))
    (when sampling
      (loop for (key value) on sampling by #'cddr
            do (unless (member key +sampling-parameter-keys+ :test #'eq)
                 (error 'invalid-completion-request
                        :reason (format nil "Unknown sampling parameter ~S." key)))
               (case key
                 (:temperature
                  (unless (and (realp value) (<= 0 value 2))
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling temperature must be a real in [0,2], got ~S." value))))
                 (:top-p
                  (unless (and (realp value) (<= 0 value 1))
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling top-p must be a real in [0,1], got ~S." value))))
                 (:top-k
                  (unless (and (integerp value) (plusp value))
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling top-k must be a positive integer, got ~S." value))))
                 ((:frequency-penalty :presence-penalty)
                  (unless (realp value)
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling ~S must be a real, got ~S." key value))))
                 (:seed
                  (unless (integerp value)
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling seed must be an integer, got ~S." value))))
                 (:stop-sequences
                  (unless (and (listp value)
                               (every (lambda (item) (and (stringp item) (plusp (length item)))) value))
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling stop-sequences must be a list of non-empty strings, got ~S." value))))
                 (:logprobs
                  (unless (member value '(t nil))
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling logprobs must be T or NIL, got ~S." value))))
                 (:logit-bias
                  (unless (%model-optional-plist-p value)
                    (error 'invalid-completion-request
                           :reason (format nil "Sampling logit-bias must be a property list, got ~S." value)))))))
    (unless (%model-optional-plist-p limits)
      (error 'invalid-completion-request
             :reason (format nil "Limits must be NIL or a property list, got ~S." limits)))
    (when limits
      (loop for (key value) on limits by #'cddr
            do (unless (member key +request-limit-keys+ :test #'eq)
                 (error 'invalid-completion-request
                        :reason (format nil "Unknown request limit ~S." key)))
               (case key
                 ((:max-output-tokens :max-input-tokens)
                  (unless (and (integerp value) (plusp value))
                    (error 'invalid-completion-request
                           :reason (format nil "Request limit ~S must be a positive integer, got ~S." key value))))
                 (:timeout
                  (unless (and (realp value) (plusp value))
                    (error 'invalid-completion-request
                           :reason (format nil "Request timeout limit must be a positive real, got ~S." value))))
                 (:max-retries
                  (unless (and (integerp value) (not (minusp value)))
                    (error 'invalid-completion-request
                           :reason (format nil "Request max-retries limit must be a non-negative integer, got ~S." value))))
                 (:max-cost
                  (unless (and (realp value) (not (minusp value)))
                    (error 'invalid-completion-request
                           :reason (format nil "Request max-cost limit must be a non-negative real, got ~S." value))))
                 (:max-tool-calls
                  (unless (and (integerp value) (not (minusp value)))
                    (error 'invalid-completion-request
                           :reason (format nil "Request max-tool-calls limit must be a non-negative integer, got ~S." value)))))))
    (unless (or (null modalities)
                (and (listp modalities)
                     (every (lambda (modality)
                              (member modality +model-modalities+ :test #'eq))
                            modalities)))
      (error 'invalid-completion-request
             :reason (format nil "Modalities must be a list of ~S values, got ~S."
                             +model-modalities+ modalities)))
    (unless (or (null temperature)
                (and (realp temperature) (>= temperature 0)))
      (error 'invalid-completion-request
             :reason (format nil "Temperature must be NIL or a non-negative real, got ~S."
                             temperature)))
    (unless (or (null max-tokens)
                (and (integerp max-tokens) (plusp max-tokens)))
      (error 'invalid-completion-request
             :reason (format nil "Max tokens must be NIL or a positive integer, got ~S."
                             max-tokens)))
    (unless (%model-optional-plist-p metadata)
      (error 'invalid-completion-request
             :reason (format nil "Request metadata must be NIL or a property list, got ~S."
                             metadata)))
    (unless (%model-optional-plist-p extensions)
      (error 'invalid-completion-request
             :reason (format nil "Request extensions must be NIL or a property list, got ~S."
                             extensions)))
    (setf (slot-value request 'messages) (copy-list messages)
          (slot-value request 'tools) (copy-list tools)
          (slot-value request 'sampling) (copy-tree sampling)
          (slot-value request 'limits) (copy-tree limits)
          (slot-value request 'modalities) (copy-list modalities)
          (slot-value request 'metadata) (copy-tree metadata)
          (slot-value request 'extensions) (copy-tree extensions))))

(defun make-model-request (&key (request-id nil request-id-supplied-p)
                                id model messages (tools nil)
                                (tool-choice :auto) (response-format :text)
                                sampling limits modalities
                                (temperature nil) (max-tokens nil)
                                metadata extensions)
  "Create a validated RFC-0006 MODEL-REQUEST."
  (make-instance 'model-request
                 :request-id (if request-id-supplied-p request-id id)
                 :model model
                 :messages messages
                 :tools tools
                 :tool-choice tool-choice
                 :response-format response-format
                 :sampling sampling
                 :limits limits
                 :modalities modalities
                 :temperature temperature
                 :max-tokens max-tokens
                 :metadata metadata
                 :extensions extensions))

(defun make-completion-request (&rest arguments)
  "Create a validated MODEL-REQUEST (COMPLETION-REQUEST-compatible constructor)."
  (apply #'make-model-request arguments))

;;; Canonical RFC-0006 Model Request accessors

(defun model-request-id (request) (completion-request-id request))
(defun model-request-messages (request) (completion-request-messages request))
(defun model-request-model (request) (completion-request-model request))
(defun model-request-tools (request) (completion-request-tools request))
(defun model-request-tool-choice (request) (completion-request-tool-choice request))
(defun model-request-response-format (request) (completion-request-response-format request))
(defun model-request-sampling (request) (completion-request-sampling request))
(defun model-request-limits (request) (completion-request-limits request))
(defun model-request-modalities (request) (completion-request-modalities request))
(defun model-request-metadata (request) (completion-request-metadata request))
(defun model-request-extensions (request) (completion-request-extensions request))

(defun request-id (request) (completion-request-id request))
(defun request-messages (request) (completion-request-messages request))
(defun request-model (request) (completion-request-model request))
(defun request-tools (request) (completion-request-tools request))
(defun request-tool-choice (request) (completion-request-tool-choice request))
(defun request-response-format (request) (completion-request-response-format request))
(defun request-sampling (request) (completion-request-sampling request))
(defun request-limits (request) (completion-request-limits request))
(defun request-modalities (request) (completion-request-modalities request))
(defun request-metadata (request) (completion-request-metadata request))
(defun request-extensions (request) (completion-request-extensions request))

;;; Responses

(defparameter +model-finish-reasons+
  '(:stop :length :tool-calls :content-filter :refusal :cancelled :error :unknown)
  "Closed set of RFC-0006 model response finish reasons.")

(defclass completion-response ()
  ((response-id :initarg :response-id
                :initarg :id
                :initform nil
                :reader completion-response-id)
   (message :initarg :message
            :reader completion-response-message)
   (finish-reason :initarg :finish-reason
                  :initform :stop
                  :reader completion-response-finish-reason)
   (model :initarg :model
          :reader completion-response-model)
   (provider-id :initarg :provider-id
                :initarg :provider
                :initform nil
                :reader completion-response-provider-id)
   (usage :initarg :usage
          :initform nil
          :reader completion-response-usage)
   (latency :initarg :latency
            :initform nil
            :reader completion-response-latency)
   (metadata :initarg :metadata
             :initarg :raw-metadata
             :initform nil
             :reader completion-response-metadata)
   (extensions :initarg :extensions
               :initform nil
               :reader completion-response-extensions))
  (:documentation "Provider-independent RFC-0006 Model Response."))

(defclass model-response (completion-response)
  ()
  (:documentation "RFC-0006 canonical MODEL-RESPONSE class (subclass of COMPLETION-RESPONSE)."))

(defmethod initialize-instance :after ((response completion-response) &key)
  (let ((response-id (completion-response-id response))
        (message (completion-response-message response))
        (finish-reason (completion-response-finish-reason response))
        (model (completion-response-model response))
        (provider-id (completion-response-provider-id response))
        (usage (completion-response-usage response))
        (latency (completion-response-latency response))
        (metadata (completion-response-metadata response))
        (extensions (completion-response-extensions response)))
    (unless (or (null response-id)
                (and (stringp response-id) (plusp (length response-id))))
      (error 'invalid-completion-response
             :reason (format nil "Response id must be NIL or a non-empty string, got ~S."
                             response-id)))
    (unless (typep message 'message)
      (error 'invalid-completion-response
             :reason (format nil "Message must be a MESSAGE, got ~S." message)))
    (unless (eq (message-role message) :assistant)
      (error 'invalid-completion-response
             :reason (format nil "Response message role must be :assistant, got ~S."
                             (message-role message))))
    (unless (member finish-reason +model-finish-reasons+ :test #'eq)
      (error 'invalid-completion-response
             :reason (format nil "Finish reason must be one of ~S, got ~S."
                             +model-finish-reasons+ finish-reason)))
    (unless (and (stringp model) (plusp (length model)))
      (error 'invalid-completion-response
             :reason (format nil "Model must be a non-empty string, got ~S." model)))
    (unless (or (null provider-id)
                (and (symbolp provider-id) provider-id))
      (error 'invalid-completion-response
             :reason (format nil "Provider id must be NIL or a non-nil symbol, got ~S."
                             provider-id)))
    (unless (or (null usage) (typep usage 'token-usage))
      (error 'invalid-completion-response
             :reason (format nil "Usage must be NIL or a TOKEN-USAGE, got ~S." usage)))
    (unless (or (null latency)
                (and (realp latency) (>= latency 0)))
      (error 'invalid-completion-response
             :reason (format nil "Response latency must be NIL or a non-negative real, got ~S."
                             latency)))
    (unless (%model-optional-plist-p metadata)
      (error 'invalid-completion-response
             :reason (format nil "Response metadata must be NIL or a property list, got ~S."
                             metadata)))
    (unless (%model-optional-plist-p extensions)
      (error 'invalid-completion-response
             :reason (format nil "Response extensions must be NIL or a property list, got ~S."
                             extensions)))
    (setf (slot-value response 'metadata) (copy-tree metadata)
          (slot-value response 'extensions) (copy-tree extensions))))

(defun make-model-response (&key (response-id nil response-id-supplied-p) id message
                               (finish-reason :stop) model
                               (provider-id nil provider-id-supplied-p) provider
                               usage latency (metadata nil metadata-supplied-p) raw-metadata
                               extensions)
  "Create a validated RFC-0006 MODEL-RESPONSE."
  (make-instance 'model-response
                 :response-id (if response-id-supplied-p response-id id)
                 :message message
                 :finish-reason finish-reason
                 :model model
                 :provider-id (if provider-id-supplied-p provider-id provider)
                 :usage usage
                 :latency latency
                 :metadata (if metadata-supplied-p metadata raw-metadata)
                 :extensions extensions))

(defun make-completion-response (&rest arguments)
  "Create a validated MODEL-RESPONSE (COMPLETION-RESPONSE-compatible constructor)."
  (apply #'make-model-response arguments))

;;; Canonical RFC-0006 Model Response accessors

(defun response-id (response) (completion-response-id response))
(defun response-model (response) (completion-response-model response))
(defun response-provider (response) (completion-response-provider-id response))
(defun response-message (response) (completion-response-message response))
(defun response-finish-reason (response) (completion-response-finish-reason response))
(defun response-usage (response) (completion-response-usage response))
(defun response-latency (response) (completion-response-latency response))
(defun response-metadata (response) (completion-response-metadata response))
(defun response-extensions (response) (completion-response-extensions response))
(defun model-response-id (response) (completion-response-id response))
(defun model-response-model (response) (completion-response-model response))
(defun model-response-provider-id (response) (completion-response-provider-id response))
(defun model-response-message (response) (completion-response-message response))
(defun model-response-finish-reason (response) (completion-response-finish-reason response))
(defun model-response-usage (response) (completion-response-usage response))
(defun model-response-metadata (response) (completion-response-metadata response))
(defun model-response-extensions (response) (completion-response-extensions response))

;;; Request freezing and deterministic digests

(defun %copy-tool-call-for-freeze (call)
  (make-tool-call :id (tool-call-id call)
                  :name (tool-call-name call)
                  :arguments (copy-list (tool-call-arguments call))))

(defun freeze-message (message)
  "Return an immutable-by-convention copy of MESSAGE including content blocks."
  (check-type message message)
  (make-message (message-role message)
                (message-content message)
                :id (message-id message)
                :name (message-name message)
                :tool-calls (mapcar #'%copy-tool-call-for-freeze
                                    (message-tool-calls message))
                :content-blocks (mapcar #'copy-content-block
                                        (%message-content-blocks message))
                :tool-call-id (message-tool-call-id message)
                :tool-name (message-tool-name message)
                :metadata (message-metadata message)
                :extensions (message-extensions message)))

(defun freeze-completion-request (request)
  "Return a deep copy of REQUEST suitable for immutable provider preparation.

Messages, content blocks, tool calls, argument plists, and tool definition
lists are copied so later caller mutation cannot affect the prepared call."
  (check-type request completion-request)
  (let ((tools
          (mapcar
           (lambda (definition)
             (make-tool-definition
              :id (tool-definition-id definition)
              :description (tool-definition-description definition)
              :parameters
              (mapcar (lambda (parameter)
                        (apply #'make-tool-parameter
                               (append
                                (list :name (tool-parameter-name parameter)
                                      :type (tool-parameter-type parameter)
                                      :description (tool-parameter-description parameter)
                                      :required-p (tool-parameter-required-p parameter))
                                (when (tool-parameter-default-supplied-p parameter)
                                  (list :default
                                        (tool-parameter-default parameter))))))
                      (tool-definition-parameters definition))
              :output-type (tool-definition-output-type definition)
              :output-validator (tool-definition-output-validator definition)
              :content-projector (tool-definition-content-projector definition)
              :timeout (tool-definition-timeout definition)
              :host-mode (tool-definition-host-mode definition)
              :concurrency-safety (tool-definition-concurrency-safety definition)
              :side-effect-p (tool-definition-side-effect-p definition)))
           (completion-request-tools request))))
    (make-model-request
     :request-id (completion-request-id request)
     :model (completion-request-model request)
     :messages (mapcar #'freeze-message (completion-request-messages request))
     :tools tools
     :tool-choice (completion-request-tool-choice request)
     :response-format (copy-tree (completion-request-response-format request))
     :sampling (copy-tree (completion-request-sampling request))
     :limits (copy-tree (completion-request-limits request))
     :modalities (copy-list (completion-request-modalities request))
     :temperature (completion-request-temperature request)
     :max-tokens (completion-request-max-tokens request)
     :metadata (copy-tree (completion-request-metadata request))
     :extensions (copy-tree (completion-request-extensions request)))))

(defun %content-block-digest-datum (block)
  (list (content-block-kind block)
        (content-block-text block)
        (cond
          ((typep block 'image-block)
           (append (list (image-block-uri block)
                         (image-block-media-type block)
                         (image-block-alt-text block))
                   (when (image-block-data block)
                     (list (image-block-data block)))))
          ((typep block 'file-block)
           (append (list (file-block-uri block)
                         (file-block-media-type block)
                         (file-block-name block)
                         (file-block-size block)
                         (file-block-digest block))
                   (when (file-block-data block)
                     (list (file-block-data block)))))
          ((typep block 'audio-block)
           (append (list (audio-block-uri block)
                         (audio-block-media-type block)
                         (audio-block-format block)
                         (audio-block-mode block)
                         (audio-block-transcript block)
                         (audio-block-duration block)
                         (audio-block-speaker-id block))
                   (when (audio-block-data block)
                     (list (audio-block-data block)))))
          ((typep block 'video-block)
           (list (video-block-uri block)
                 (video-block-duration block)
                 (mapcar (lambda (frame)
                           (list (video-frame-timestamp frame)
                                 (%content-block-digest-datum
                                  (video-frame-image frame))
                                 (video-frame-metadata frame)))
                         (video-block-frames block))))
          ((typep block 'document-block)
           (append (list (document-block-uri block)
                         (document-block-media-type block)
                         (document-block-filename block)
                         (document-block-size block)
                         (document-block-digest block)
                         (document-block-text-extraction block))
                   (when (document-block-data block)
                     (list (document-block-data block)))))
          ((typep block 'json-block)
           (list (json-block-value block)
                 (json-block-schema block)))
          ((typep block 'refusal-block)
           (list (refusal-block-text block)))
          ((typep block 'untrusted-text-block)
           (list (untrusted-text-block-text block)
                 (untrusted-text-block-source block)))
          ((typep block 'tool-result-block)
           (let ((content (tool-result-block-content block)))
             (list (tool-result-block-tool-call-id block)
                   (tool-result-block-name block)
                   (if (stringp content)
                       content
                       (mapcar #'%content-block-digest-datum content))
                   (tool-result-block-error-p block)
                   (tool-result-block-metadata block))))
          ((typep block 'tool-call-block)
           (let ((call (tool-call-block-tool-call block)))
             (list (tool-call-id call)
                   (tool-call-name call)
                   (copy-list (tool-call-arguments call)))))
          (t nil))))

(defun %message-digest-datum (message)
  (list :role (message-role message)
        :content (message-content message)
        :content-blocks (mapcar #'%content-block-digest-datum
                                (%message-content-blocks message))
        :tool-calls (mapcar (lambda (call)
                              (list (tool-call-id call)
                                    (tool-call-name call)
                                    (copy-list (tool-call-arguments call))))
                            (message-tool-calls message))
        :tool-call-id (message-tool-call-id message)
        :tool-name (message-tool-name message)))

(defun completion-request-digest (request)
  "Return a deterministic 64-bit FNV-1a digest hex string for REQUEST."
  (check-type request completion-request)
  (let* ((datum (list :model (completion-request-model request)
                      :temperature (completion-request-temperature request)
                      :max-tokens (completion-request-max-tokens request)
                      :messages (mapcar #'%message-digest-datum
                                        (completion-request-messages request))
                      :tools (mapcar #'tool-definition-id
                                     (completion-request-tools request))))
         (text (let ((*print-readably* t)
                     (*print-pretty* nil)
                     (*print-circle* nil)
                     (*print-length* nil)
                     (*print-level* nil))
                 (prin1-to-string datum)))
         (hash #xcbf29ce484222325)
         (prime #x100000001b3)
         (mask #xffffffffffffffff))
    (loop for character across text
          do (setf hash (logand mask (logxor hash (char-code character)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))
