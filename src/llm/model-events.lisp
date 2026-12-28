(in-package #:ailh-llm)

;;; Model lifecycle event payloads, redaction, and Kernel event publication

(defparameter +model-request-started-event-type+ :model/request-started
  "Event emitted when a model request starts executing.")

(defparameter +model-request-completed-event-type+ :model/request-completed
  "Event emitted when a non-streaming model request completes.")

(defparameter +model-request-failed-event-type+ :model/request-failed
  "Event emitted when a model request fails or is cancelled before a stream opens.")

(defparameter +model-stream-started-event-type+ :model/stream-started
  "Event emitted when a model stream has been opened.")

(defparameter +model-stream-completed-event-type+ :model/stream-completed
  "Event emitted when a model stream reaches a non-cancelled terminal state.")

(defparameter +model-stream-cancelled-event-type+ :model/stream-cancelled
  "Event emitted when a model stream is cancelled.")

(defun model-lifecycle-event-types ()
  "Return the ordered list of model lifecycle event types."
  (list +model-request-started-event-type+
        +model-request-completed-event-type+
        +model-request-failed-event-type+
        +model-stream-started-event-type+
        +model-stream-completed-event-type+
        +model-stream-cancelled-event-type+))

(defparameter +model-lifecycle-event-types+ (model-lifecycle-event-types)
  "Ordered list of all model lifecycle event type keywords.")

(defun model-usage-data (usage)
  "Return a safe plist representation of USAGE including cached/reasoning fields."
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage)
          :cached-input-tokens (token-usage-cached-input-tokens usage)
          :reasoning-tokens (token-usage-reasoning-tokens usage)
          :audio-input-tokens (token-usage-audio-input-tokens usage)
          :audio-output-tokens (token-usage-audio-output-tokens usage)
          :image-input-tokens (token-usage-image-input-tokens usage)
          :estimated-p (not (null (token-usage-estimated-p usage))))))

(defun %model-event-proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %model-event-safe-value (value depth &optional (budget 128))
  "Return a redacted, bounded, serializable copy of VALUE, or NIL if unsafe."
  (when (> depth 12)
    (return-from %model-event-safe-value nil))
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((stringp value) (redact-sensitive-text value))
    ((or (keywordp value) (numberp value)) value)
    ((symbolp value) (symbol-name value))
    ((consp value)
     (if (and (%model-event-proper-list-p value)
              (evenp (length value))
              (or (null value) (keywordp (first value))))
         (let ((result '())
               (remaining (min budget (ash (length value) -1))))
           (loop for (key val) on value by #'cddr
                 while (plusp remaining)
                 do (decf remaining)
                    (let ((safe-key (if (symbolp key) key nil)))
                      (when safe-key
                        (setf result
                              (append result
                                      (list key
                                            (if (member key
                                                        '(:api-key :api_key
                                                          :authorization :password
                                                          :secret :token :credential
                                                          :idempotency-key)
                                                        :test #'eq)
                                                "[REDACTED]"
                                                (%model-event-safe-value
                                                 val (1+ depth) remaining))))))))
           result)
         (when (and (%model-event-proper-list-p value)
                    (<= (length value) budget))
           (mapcar (lambda (item)
                     (%model-event-safe-value item (1+ depth) budget))
                   value))))
    (t nil)))

(defun %model-event-safe-metadata (metadata)
  (when (and metadata
             (%model-event-proper-list-p metadata)
             (evenp (length metadata))
             (or (null metadata) (keywordp (first metadata))))
    (%model-event-safe-value (redact-sensitive-data metadata) 0 64)))

(defun %model-event-truncate (text limit)
  (if (> (length text) limit)
      (concatenate 'string (subseq text 0 limit) "...")
      text))

(defun %model-event-error-message (condition)
  (when condition
    (let ((text (cond
                  ((typep condition 'provider-error)
                   (provider-error-message condition))
                  (t
                   (format nil "~A" condition)))))
      (when text
        (%model-event-truncate (redact-sensitive-text text) 512)))))

(defun %model-event-error-code (condition)
  (when (and condition (typep condition 'provider-error))
    (let ((code (provider-error-code condition)))
      (if (or (keywordp code) (stringp code) (null code))
          code
          (symbol-name code)))))

(defun model-event-payload (context &key status condition)
  "Return a redacted, serializable model lifecycle event payload for CONTEXT.

STATUS is the lifecycle status keyword. CONDITION, when supplied, contributes
redacted error/audit metadata."
  (check-type context model-request-context)
  (let* ((operation (if (request-context-stream-p context) :stream :complete))
         (provider-id (or (request-context-selected-provider context)
                          (request-context-provider-id context)))
         (usage (model-usage-data (request-context-usage context)))
         (cost (copy-tree (request-context-cost context)))
         (error-category (and condition (model-error-category condition))))
    (list :request-id (request-context-id context)
          :operation operation
          :status (or status :started)
          :provider-id provider-id
          :model (request-context-selected-model context)
          :finish-reason (request-context-finish-reason context)
          :attempt-count (length (request-context-attempts context))
          :retry-count (request-context-retry-count context)
          :fallback-count (request-context-fallback-count context)
          :usage usage
          :usage-source (request-context-usage-source context)
          :cost cost
          :duration-seconds (request-context-duration-seconds context)
          :stream-metrics (copy-tree (request-context-stream-metrics context))
          :trace-id (request-context-trace-id context)
          :span-id (request-context-span-id context)
          :parent-span-id (request-context-parent-span-id context)
          :correlation-id (request-context-correlation-id context)
          :session-id (request-context-session-id context)
          :agent-id (request-context-agent-id context)
          :run-id (request-context-run-id context)
          :task-id (request-context-task-id context)
          :runtime-id (request-context-runtime-id context)
          :execution-status (request-context-execution-status context)
          :uncertain-execution-p
          (not (null (request-context-uncertain-execution-p context)))
          :error (and condition (%model-event-error-message condition))
          :error-category error-category
          :error-code (%model-event-error-code condition)
          :redaction-applied-p t
          :metadata (%model-event-safe-metadata
                     (request-context-metadata context)))))

(defun %model-event-kernel (gateway context)
  (let* ((kernel-context
           (or (request-context-kernel-context context)
               (model-gateway-context gateway)))
         (kernel (or (and (typep kernel-context 'context)
                          (context-kernel kernel-context))
                     (current-kernel))))
    kernel))

(defun %model-event-correlation-id (context)
  (or (request-context-correlation-id context)
      (request-context-run-id context)
      (request-context-id context)))

(defun %model-event-causation-id (context)
  (or (request-context-run-id context)
      (request-context-id context)))

(defun emit-model-event (gateway context event-type &key status condition)
  "Emit a model lifecycle EVENT-TYPE for CONTEXT through the Kernel event bus.

Returns the payload when emitted, or NIL when no Kernel is attached. Event
publication is best-effort; failures do not alter model execution outcomes."
  (check-type context model-request-context)
  (unless (member event-type +model-lifecycle-event-types+ :test #'eq)
    (error 'model-gateway-error
           :reason (format nil "Unknown model lifecycle event type ~S." event-type)
           :code :invalid-model-event))
  (let ((kernel (%model-event-kernel gateway context)))
    (when kernel
      (let ((payload (model-event-payload context
                                          :status status
                                          :condition condition)))
        (handler-case
            (kernel-emit-event kernel event-type
                               :data payload
                               :source :model-gateway
                               :correlation-id (%model-event-correlation-id context)
                               :causation-id (%model-event-causation-id context))
          (error () nil))
        payload))))
