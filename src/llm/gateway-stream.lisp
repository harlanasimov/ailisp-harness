(in-package #:ailh-llm)

;;; Gateway stream wrapper

(defclass gateway-llm-stream (llm-stream)
  ((inner :initarg :inner :reader gateway-llm-stream-inner)
   (gateway :initarg :gateway :reader gateway-llm-stream-gateway)
   (context :initarg :context :reader gateway-llm-stream-context-slot)
   (span :initarg :span :reader gateway-llm-stream-span)
   (request :initarg :request :reader gateway-llm-stream-request)
   (operation :initarg :operation :reader gateway-llm-stream-operation)
   (chunk-count :initform 0 :accessor %gateway-stream-chunk-count)
   (first-event-at :initform nil :accessor %gateway-stream-first-event-at)
   (text-characters :initform 0 :accessor %gateway-stream-text-characters)
   (usage :initform nil :accessor %gateway-stream-usage)
   (finish-reason :initform nil :accessor %gateway-stream-finish-reason)
   (finish-error :initform nil :accessor %gateway-stream-finish-error)
   (finished-p :initform nil :accessor %gateway-stream-finished-p)
   (closed-p :initform nil :accessor %gateway-stream-closed-p))
  (:documentation "Instrumented LLM stream wrapper owned by a model gateway request."))

(defun gateway-stream-request-context (stream)
  "Return the MODEL-REQUEST-CONTEXT associated with gateway STREAM, or NIL."
  (and (typep stream 'gateway-llm-stream)
       (gateway-llm-stream-context-slot stream)))

(defun %gateway-stream-metrics (stream)
  (let* ((context (gateway-llm-stream-context-slot stream))
         (started (request-context-started-at context))
         (first-at (%gateway-stream-first-event-at stream)))
    (list :time-to-first-token (and first-at (max 0 (- first-at started)))
          :chunk-count (%gateway-stream-chunk-count stream)
          :duration-seconds (max 0 (- (platform-now) started))
          :interruption-reason
          (and (%gateway-stream-finish-error stream)
               (prin1-to-string (type-of (%gateway-stream-finish-error stream)))))))

(defun %gateway-finish-stream (stream &key status error)
  (unless (%gateway-stream-finished-p stream)
    (setf (%gateway-stream-finished-p stream) t)
    (let* ((gateway (gateway-llm-stream-gateway stream))
           (context (gateway-llm-stream-context-slot stream))
           (request (gateway-llm-stream-request stream))
           (span (gateway-llm-stream-span stream))
           (operation (gateway-llm-stream-operation stream))
           (usage (%gateway-stream-usage stream))
           (metrics (%gateway-stream-metrics stream))
           (effective-status (or status
                                 (if (%gateway-stream-finish-error stream) :error :ok))))
      (multiple-value-bind (accounted usage-source)
          (model-usage-accounting request
                                  :usage usage
                                  :estimated-completion-tokens
                                  (ceiling (%gateway-stream-text-characters stream) 4))
        (let* ((provider-id (or (request-context-selected-provider context)
                                (request-context-provider-id context)))
               (model (or (request-context-selected-model context)
                          (completion-request-model request)))
               (pricing (%gateway-resolve-pricing gateway provider-id model))
               (cost (compute-model-cost pricing accounted :usage-source usage-source)))
          (setf (request-context-usage context) accounted
                (request-context-usage-source context) usage-source
                (request-context-cost context) cost
                (request-context-finish-reason context)
                (or (%gateway-stream-finish-reason stream)
                    (and error :stream-error))
                (request-context-stream-metrics context) metrics
                (request-context-duration-seconds context)
                (getf metrics :duration-seconds)
                (request-context-error context)
                (or error
                    (and (%gateway-stream-finish-error stream)
                         (prin1-to-string
                          (type-of (%gateway-stream-finish-error stream)))))
                (request-context-execution-status context)
                (cond
                  ((eq effective-status :ok) :completed)
                  ((eq effective-status :cancelled) :cancelled)
                  ((request-context-uncertain-execution-p context) :uncertain)
                  (t :failed))
                (request-context-ended-p context) t)
          (%gateway-finish-request-span gateway context span effective-status
                                        :usage accounted
                                        :usage-source usage-source
                                        :cost cost
                                        :finish-reason (request-context-finish-reason context)
                                        :stream-metrics metrics
                                        :operation operation)
          (emit-model-event
           gateway context
           (if (eq effective-status :cancelled)
               +model-stream-cancelled-event-type+
               +model-stream-completed-event-type+)
           :status (cond
                     ((eq effective-status :ok) :completed)
                     ((eq effective-status :cancelled) :cancelled)
                     (t :failed))
           :condition (or error (%gateway-stream-finish-error stream)))
          (%gateway-bump-stats
           gateway
           :requests 1
           :prompt-tokens (or (token-usage-prompt-tokens accounted) 0)
           :completion-tokens (or (token-usage-completion-tokens accounted) 0)
           :total-tokens (or (token-usage-total-tokens accounted) 0)
           :cost cost)
          (%gateway-record-metric
           gateway "model.requests" :counter 1
           (%gateway-octet-pairs
            (list :provider-id provider-id
                  :model model
                  :operation operation
                  :status effective-status
                  :usage-source usage-source)))
          (%gateway-record-metric
           gateway "model.tokens.prompt" :counter
           (or (token-usage-prompt-tokens accounted) 0)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.tokens.completion" :counter
           (or (token-usage-completion-tokens accounted) 0)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.tokens.total" :counter
           (or (token-usage-total-tokens accounted) 0)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (when (and cost (getf cost :available-p))
            (%gateway-record-metric
             gateway "model.cost.estimated" :gauge (getf cost :total-cost)
             (%gateway-octet-pairs
              (list :provider-id provider-id
                    :model model
                    :currency (getf cost :currency)
                    :usage-source usage-source))))
          (%gateway-record-metric
           gateway "model.stream.time_to_first_token" :gauge
           (or (getf metrics :time-to-first-token) -1)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.stream.chunks" :counter
           (getf metrics :chunk-count)
           (%gateway-octet-pairs (list :provider-id provider-id :model model)))
          (%gateway-record-metric
           gateway "model.duration.seconds" :gauge
           (getf metrics :duration-seconds)
           (%gateway-octet-pairs
            (list :provider-id provider-id :model model :status effective-status))))))))

(defun %gateway-stream-observe-event (stream event)
  (when event
    (incf (%gateway-stream-chunk-count stream))
    (when (null (%gateway-stream-first-event-at stream))
      (setf (%gateway-stream-first-event-at stream) (platform-now)))
    (typecase event
      (text-delta
       (incf (%gateway-stream-text-characters stream)
             (length (or (text-delta-text event) ""))))
      (reasoning-delta
       (incf (%gateway-stream-text-characters stream)
             (length (or (reasoning-delta-text event) ""))))
      (usage-event
       (setf (%gateway-stream-usage stream) (usage-event-usage event)))
      (stream-finish
       (when (stream-finish-usage event)
         (setf (%gateway-stream-usage stream) (stream-finish-usage event)))
       (setf (%gateway-stream-finish-reason stream)
             (stream-finish-finish-reason event)
             (%gateway-stream-finish-error stream)
             (stream-finish-error event))
       (%gateway-finish-stream stream
                               :status (if (stream-finish-error event)
                                           :error :ok)
                               :error (stream-finish-error event)))))
  event)

(defmethod llm-stream-next ((stream gateway-llm-stream))
  (when (%gateway-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (with-telemetry-context
      ((request-context-telemetry-context
        (gateway-llm-stream-context-slot stream)))
    (handler-case
        (%gateway-stream-observe-event
         stream (llm-stream-next (gateway-llm-stream-inner stream)))
      (error (condition)
        (%gateway-finish-stream stream
                                :status (if (typep condition 'llm-stream-cancelled)
                                            :cancelled :error)
                                :error condition)
        (error condition)))))

(defmethod llm-stream-close ((stream gateway-llm-stream))
  (unless (%gateway-stream-closed-p stream)
    (setf (%gateway-stream-closed-p stream) t)
    (ailh-kernel:with-cleanup-errors-ignored
       (llm-stream-close (gateway-llm-stream-inner stream)))
    (unless (%gateway-stream-finished-p stream)
      (%gateway-finish-stream stream :status :ok)))
  nil)

(defmethod llm-stream-cancel ((stream gateway-llm-stream))
  (setf (%gateway-stream-closed-p stream) t)
  (ailh-kernel:with-cleanup-errors-ignored
       (llm-stream-cancel (gateway-llm-stream-inner stream)))
  (unless (%gateway-stream-finished-p stream)
    (%gateway-finish-stream stream :status :cancelled
                            :error (make-condition 'llm-stream-cancelled
                                                   :provider-id
                                                   (request-context-selected-provider
                                                    (gateway-llm-stream-context-slot stream))
                                                   :reason "Stream was cancelled.")))
  nil)

(defun %make-gateway-llm-stream (gateway request context inner span operation)
  (make-instance 'gateway-llm-stream
                 :inner inner
                 :gateway gateway
                 :context context
                 :span span
                 :request request
                 :operation operation))

