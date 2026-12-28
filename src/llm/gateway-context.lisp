(in-package #:ailh-llm)

;;; Model gateway request context and gateway class

(defun %gateway-id-string-p (value)
  (and (stringp value)
       (plusp (length value))
       (not (position #\Newline value))
       (not (position #\Return value))))

(defun %gateway-optional-id (value description)
  (unless (or (null value) (%gateway-id-string-p value))
    (error 'model-gateway-error
           :reason (format nil "~A must be NIL or a non-empty single-line string, got ~S."
                           description value)
           :code :invalid-request-context))
  value)

(defun %make-request-id ()
  (format nil "model-request-~D-~D-~A"
          (platform-universal-time)
          (round (* 1000000 (platform-now)))
          (gensym "MODEL-REQUEST")))

(defclass model-request-context ()
  ((request-id :initarg :request-id :reader request-context-id)
   (started-at :initarg :started-at :reader request-context-started-at)
   (started-universal-time :initarg :started-universal-time
                           :reader request-context-started-universal-time)
   (deadline :initarg :deadline :initform nil :reader request-context-deadline)
   (telemetry-context :initarg :telemetry-context :reader request-context-telemetry-context)
   (trace-id :accessor request-context-trace-id)
   (span-id :accessor request-context-span-id)
   (parent-span-id :accessor request-context-parent-span-id)
   (correlation-id :accessor request-context-correlation-id)
   (cancellation-token :initarg :cancellation-token :initform nil
                       :accessor request-context-cancellation-token)
   (kernel-context :initarg :kernel-context :initform nil
                   :accessor request-context-kernel-context)
   (agent-id :initarg :agent-id :initform nil :reader request-context-agent-id)
   (run-id :initarg :run-id :initform nil :reader request-context-run-id)
   (task-id :initarg :task-id :initform nil :reader request-context-task-id)
   (runtime-id :initarg :runtime-id :initform nil :reader request-context-runtime-id)
   (session-id :initarg :session-id :initform nil :reader request-context-session-id)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader request-context-idempotency-key)
   (execution-status :initarg :execution-status :initform :pending
                     :accessor request-context-execution-status)
   (uncertain-execution-p :initform nil
                          :accessor request-context-uncertain-execution-p)
   (uncertain-execution-reason :initform nil
                               :accessor request-context-uncertain-execution-reason)
   (estimated-input-tokens :initarg :estimated-input-tokens :initform nil
                           :accessor request-context-estimated-input-tokens)
   (access-policy-decision :initform nil
                           :accessor request-context-access-policy-decision)
   (provider-id :initarg :provider-id :initform nil
                :accessor request-context-provider-id)
   (selected-provider :initarg :selected-provider :initform nil
                      :accessor request-context-selected-provider)
   (selected-model :initarg :selected-model :initform nil
                   :accessor request-context-selected-model)
   (attempts :initform nil :accessor request-context-attempts)
   (metadata :initarg :metadata :initform nil :accessor request-context-metadata)
   (usage :initarg :usage :initform nil :accessor request-context-usage)
   (usage-source :initarg :usage-source :initform nil
                 :accessor request-context-usage-source)
   (cost :initarg :cost :initform nil :accessor request-context-cost)
   (finish-reason :initarg :finish-reason :initform nil
                  :accessor request-context-finish-reason)
   (error :initarg :error :initform nil :accessor request-context-error)
   (duration-seconds :initarg :duration-seconds :initform nil
                     :accessor request-context-duration-seconds)
   (retry-count :initform 0 :accessor request-context-retry-count)
   (fallback-count :initform 0 :accessor request-context-fallback-count)
   (stream-p :initarg :stream-p :initform nil :accessor request-context-stream-p)
   (stream-metrics :initform nil :accessor request-context-stream-metrics)
   (ended-p :initform nil :accessor request-context-ended-p))
  (:documentation "Structured lifecycle, attribution, and accounting state for one model gateway request."))

(defun make-model-request-context (&key request-id telemetry-context deadline
                                        cancellation-token correlation-id trace-id
                                        span-id parent-span-id agent-id run-id task-id
                                        runtime-id session-id idempotency-key
                                        execution-status estimated-input-tokens
                                        provider-id selected-provider selected-model
                                        metadata stream-p kernel-context)
  "Create a structured MODEL-REQUEST-CONTEXT.

KERNEL-CONTEXT, when supplied, bridges Kernel trace/correlation/runtime identity
and cancellation into the model request lifecycle."
  (check-type kernel-context (or null context))
  (let* ((id (or request-id (%make-request-id)))
         (base (cond
                 (telemetry-context
                  (check-type telemetry-context telemetry-context)
                  telemetry-context)
                 ((or trace-id span-id correlation-id)
                  (make-telemetry-context
                   :trace-id trace-id
                   :span-id span-id
                   :parent-span-id parent-span-id
                   :correlation-id correlation-id
                   :session-id session-id
                   :agent-id agent-id
                   :run-id run-id
                   :task-id task-id
                   :runtime-id runtime-id
                   :request-id id
                   :metadata metadata))
                 ((current-telemetry-context)
                  (current-telemetry-context))
                 (kernel-context
                  (make-telemetry-context
                   :trace-id (context-trace-id kernel-context)
                   :correlation-id (or correlation-id
                                       (context-correlation-id kernel-context))
                   :session-id session-id
                   :agent-id agent-id
                   :run-id run-id
                   :task-id task-id
                   :runtime-id (or runtime-id
                                   (context-runtime-id kernel-context))
                   :request-id id
                   :metadata metadata))
                 (t
                  (make-telemetry-context
                   :session-id session-id
                   :agent-id agent-id
                   :run-id run-id
                   :task-id task-id
                   :runtime-id runtime-id
                   :request-id id
                   :correlation-id correlation-id
                   :metadata metadata))))
         (context (make-instance 'model-request-context
                                 :request-id id
                                 :started-at (platform-now)
                                 :started-universal-time (platform-universal-time)
                                 :deadline deadline
                                 :telemetry-context base
                                 :cancellation-token
                                 (or cancellation-token
                                     (and kernel-context
                                          (context-cancellation-token
                                           kernel-context)))
                                 :kernel-context kernel-context
                                 :agent-id (or agent-id
                                               (telemetry-context-agent-id base))
                                 :run-id (or run-id
                                             (telemetry-context-run-id base))
                                 :task-id (or task-id
                                              (telemetry-context-task-id base))
                                 :runtime-id (or runtime-id
                                                 (telemetry-context-runtime-id base))
                                 :session-id (or session-id
                                                 (telemetry-context-session-id base))
                                 :idempotency-key idempotency-key
                                 :execution-status (or execution-status :pending)
                                 :estimated-input-tokens estimated-input-tokens
                                 :provider-id provider-id
                                 :selected-provider selected-provider
                                 :selected-model selected-model
                                 :metadata metadata
                                 :stream-p stream-p)))
    (setf (request-context-trace-id context)
          (or trace-id (telemetry-context-trace-id base))
          (request-context-span-id context)
          (or span-id (telemetry-context-span-id base))
          (request-context-parent-span-id context)
          (or parent-span-id (telemetry-context-parent-span-id base))
          (request-context-correlation-id context)
          (or correlation-id (telemetry-context-correlation-id base)))
    context))

(defun %request-context-set-telemetry (context telemetry-context)
  (check-type context model-request-context)
  (check-type telemetry-context telemetry-context)
  (setf (slot-value context 'telemetry-context) telemetry-context
        (request-context-trace-id context)
        (telemetry-context-trace-id telemetry-context)
        (request-context-span-id context)
        (telemetry-context-span-id telemetry-context)
        (request-context-parent-span-id context)
        (telemetry-context-parent-span-id telemetry-context)
        (request-context-correlation-id context)
        (telemetry-context-correlation-id telemetry-context))
  context)

(defun %request-context-add-attempt (context attempt)
  (setf (request-context-attempts context)
        (append (request-context-attempts context) (list attempt)))
  attempt)

(defun model-request-context-data (context)
  "Return a safe plist summary for REQUEST CONTEXT."
  (check-type context model-request-context)
  (list :request-id (request-context-id context)
        :started-at (request-context-started-at context)
        :duration-seconds (request-context-duration-seconds context)
        :deadline-present-p (not (null (request-context-deadline context)))
        :trace-id (request-context-trace-id context)
        :span-id (request-context-span-id context)
        :parent-span-id (request-context-parent-span-id context)
        :correlation-id (request-context-correlation-id context)
        :agent-id (request-context-agent-id context)
        :run-id (request-context-run-id context)
        :task-id (request-context-task-id context)
        :runtime-id (request-context-runtime-id context)
        :session-id (request-context-session-id context)
        :idempotency-key (request-context-idempotency-key context)
        :execution-status (request-context-execution-status context)
        :uncertain-execution-p (request-context-uncertain-execution-p context)
        :uncertain-execution-reason (request-context-uncertain-execution-reason context)
        :estimated-input-tokens (request-context-estimated-input-tokens context)
        :access-policy-decision (copy-tree (request-context-access-policy-decision context))
        :provider-id (request-context-provider-id context)
        :selected-provider (request-context-selected-provider context)
        :selected-model (request-context-selected-model context)
        :attempts (copy-tree (request-context-attempts context))
        :retry-count (request-context-retry-count context)
        :fallback-count (request-context-fallback-count context)
        :usage (and (request-context-usage context)
                    (token-usage-data (request-context-usage context)))
        :usage-source (request-context-usage-source context)
        :cost (copy-tree (request-context-cost context))
        :finish-reason (request-context-finish-reason context)
        :error (request-context-error context)
        :stream-p (request-context-stream-p context)
        :stream-metrics (copy-tree (request-context-stream-metrics context))
        :metadata (copy-tree (request-context-metadata context))))

;;; Request metadata identity/deadline/idempotency propagation

(defun %coerce-context-id (value)
  (cond
    ((null value) nil)
    ((stringp value) (and (plusp (length value)) value))
    ((and (symbolp value) value) (symbol-name value))
    (t nil)))

(defun %request-context-hint-value (request key)
  (let* ((metadata (completion-request-metadata request))
         (nested (and (listp metadata) (getf metadata :request-context)))
         (extensions (completion-request-extensions request)))
    (or (and (listp metadata) (getf metadata key))
        (and (listp nested) (getf nested key))
        (and (listp extensions) (getf extensions key)))))

(defun request-context-hints-from-request (request)
  "Return identity, deadline, idempotency, and token hints from REQUEST."
  (check-type request completion-request)
  (let ((hints '()))
    (dolist (key '(:request-id :correlation-id :trace-id :span-id :parent-span-id
                   :agent-id :run-id :task-id :runtime-id :session-id))
      (let ((value (%coerce-context-id
                    (if (eq key :request-id)
                        (or (completion-request-id request)
                            (%request-context-hint-value request key))
                        (%request-context-hint-value request key)))))
        (when value
          (setf hints (append hints (list key value))))))
    (let ((idempotency (or (getf (completion-request-metadata request) :idempotency-key)
                           (getf (completion-request-extensions request) :idempotency-key))))
      (when (and (stringp idempotency) (plusp (length idempotency)))
        (setf hints (append hints (list :idempotency-key idempotency)))))
    (let ((timeout (getf (completion-request-limits request) :timeout)))
      (when (and (realp timeout) (plusp timeout))
        (setf hints (append hints (list :timeout timeout)))))
    hints))

(defun %context-effective-id (current hint)
  (or (%coerce-context-id current) (%coerce-context-id hint)))

(defun %telemetry-context-with-hints (context hints)
  (let ((base (request-context-telemetry-context context)))
    (make-telemetry-context
     :trace-id (or (telemetry-context-trace-id base)
                   (getf hints :trace-id))
     :span-id (or (telemetry-context-span-id base)
                  (getf hints :span-id))
     :parent-span-id (or (telemetry-context-parent-span-id base)
                         (getf hints :parent-span-id))
     :correlation-id (or (telemetry-context-correlation-id base)
                         (getf hints :correlation-id))
     :session-id (or (request-context-session-id context)
                     (telemetry-context-session-id base)
                     (getf hints :session-id))
     :agent-id (or (request-context-agent-id context)
                   (telemetry-context-agent-id base)
                   (getf hints :agent-id))
     :run-id (or (request-context-run-id context)
                 (telemetry-context-run-id base)
                 (getf hints :run-id))
     :task-id (or (request-context-task-id context)
                  (telemetry-context-task-id base)
                  (getf hints :task-id))
     :runtime-id (or (request-context-runtime-id context)
                     (telemetry-context-runtime-id base)
                     (getf hints :runtime-id))
     :request-id (request-context-id context)
     :metadata (telemetry-context-metadata base))))

(defun %apply-request-context-hints (context request)
  "Fill missing identity/deadline/idempotency fields on CONTEXT from REQUEST."
  (check-type context model-request-context)
  (let* ((hints (request-context-hints-from-request request))
         (merged-telemetry (%telemetry-context-with-hints context hints)))
    (setf (slot-value context 'telemetry-context) merged-telemetry
          (request-context-trace-id context) (telemetry-context-trace-id merged-telemetry)
          (request-context-span-id context) (telemetry-context-span-id merged-telemetry)
          (request-context-parent-span-id context)
          (telemetry-context-parent-span-id merged-telemetry)
          (request-context-correlation-id context)
          (telemetry-context-correlation-id merged-telemetry))
    (flet ((fill-slot (slot-name hint-key)
             (when (null (slot-value context slot-name))
               (let ((value (%coerce-context-id (getf hints hint-key))))
                 (when value (setf (slot-value context slot-name) value))))))
      (fill-slot 'agent-id :agent-id)
      (fill-slot 'run-id :run-id)
      (fill-slot 'task-id :task-id)
      (fill-slot 'runtime-id :runtime-id)
      (fill-slot 'session-id :session-id))
    (when (and (null (request-context-idempotency-key context))
               (getf hints :idempotency-key))
      (setf (slot-value context 'idempotency-key) (getf hints :idempotency-key)))
    (when (and (null (request-context-deadline context))
               (getf hints :timeout))
      (setf (slot-value context 'deadline)
            (make-platform-deadline (getf hints :timeout))))
    (when (and (null (request-context-cancellation-token context))
               (request-context-kernel-context context))
      (setf (request-context-cancellation-token context)
            (context-cancellation-token (request-context-kernel-context context))))
    context))

(defun request-context-request-id-hint (request)
  (getf (request-context-hints-from-request request) :request-id))

(defclass model-gateway ()
  ((name :initarg :name :initform "model-gateway" :reader model-gateway-name)
   (context :initarg :context :initform nil :reader model-gateway-context)
   (provider-registry :initarg :provider-registry :initform nil
                      :reader model-gateway-provider-registry)
   (middleware :initarg :middleware :initform nil :reader model-gateway-middleware)
   (configuration :initarg :configuration :initform nil
                  :reader model-gateway-configuration)
   (pricing :initarg :pricing :initform nil :reader model-gateway-pricing)
   (telemetry-collector :initarg :telemetry-collector :initform nil
                        :reader model-gateway-telemetry-collector)
   (default-retry-policy :initarg :default-retry-policy :initform nil
                         :reader model-gateway-default-retry-policy)
   (default-timeout :initarg :default-timeout :initform nil
                    :reader model-gateway-default-timeout)
   (max-prompt-tokens :initarg :max-prompt-tokens :initform nil
                      :reader model-gateway-max-prompt-tokens)
   (max-total-tokens :initarg :max-total-tokens :initform nil
                     :reader model-gateway-max-total-tokens)
   (router :initarg :router :initform nil :reader model-gateway-router)
   (access-policy :initarg :access-policy :initform nil
                  :reader model-gateway-access-policy)
   (health-registry :initarg :health-registry :initform nil
                    :reader model-gateway-health-registry)
   (model-aliases :initarg :model-aliases :initform nil
                  :reader model-gateway-model-aliases)
   (state :initarg :state :initform :initialized :accessor gateway-state)
   (stats :initform (list :requests 0 :attempts 0 :retries 0 :fallbacks 0
                          :prompt-tokens 0 :completion-tokens 0 :total-tokens 0
                          :cost-totals nil)
          :accessor %gateway-stats)
   (stats-lock :initform (make-lock :name "model-gateway-stats")
               :reader %gateway-stats-lock))
  (:documentation "Provider-independent model gateway: middleware chain, capability validation, routing/fallback, retries, accounting, and telemetry."))

(defun model-gateway-stats (gateway)
  "Return a snapshot plist of gateway counters."
  (check-type gateway model-gateway)
  (with-lock ((%gateway-stats-lock gateway))
    (let ((stats (%gateway-stats gateway)))
      (list :requests (getf stats :requests)
            :attempts (getf stats :attempts)
            :retries (getf stats :retries)
            :fallbacks (getf stats :fallbacks)
            :prompt-tokens (getf stats :prompt-tokens)
            :completion-tokens (getf stats :completion-tokens)
            :total-tokens (getf stats :total-tokens)
            :cost-totals (copy-tree (getf stats :cost-totals))))))
