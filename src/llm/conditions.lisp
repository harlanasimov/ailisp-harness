(in-package #:ailh-llm)

(define-condition llm-error (harness-error)
  ()
  (:documentation "Base condition for all LLM abstraction errors."))

(define-condition invalid-llm-message (llm-error)
  ((reason :initarg :reason
           :reader invalid-llm-message-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid LLM message: ~A"
                     (invalid-llm-message-reason condition))))
  (:documentation "Signaled when a message has an invalid role or content."))

(define-condition invalid-completion-request (llm-error)
  ((reason :initarg :reason
           :reader invalid-completion-request-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid completion request: ~A"
                     (invalid-completion-request-reason condition))))
  (:documentation "Signaled when a completion request fails validation."))

(define-condition invalid-completion-response (llm-error)
  ((reason :initarg :reason
           :reader invalid-completion-response-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid completion response: ~A"
                     (invalid-completion-response-reason condition))))
  (:documentation "Signaled when a completion response or token usage is invalid."))

(define-condition invalid-stream-event (llm-error)
  ((reason :initarg :reason
           :reader invalid-stream-event-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid stream event: ~A"
                     (invalid-stream-event-reason condition))))
  (:documentation "Signaled when a stream event is malformed."))

(define-condition invalid-retry-policy (llm-error)
  ((reason :initarg :reason
           :reader invalid-retry-policy-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid retry policy: ~A"
                     (invalid-retry-policy-reason condition))))
  (:documentation "Signaled when a retry policy is configured with invalid values."))

(define-condition provider-registry-missing (llm-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No provider registry is installed in the context.")))
  (:documentation "Signaled when resolving a provider from a context without a registry."))

(define-condition model-gateway-missing (llm-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No model gateway is installed in the context.")))
  (:documentation "Signaled when a context convenience API has no installed model gateway."))

(define-condition unknown-provider (llm-error)
  ((provider-id :initarg :provider-id
                :reader unknown-provider-id))
  (:report (lambda (condition stream)
             (format stream "No provider with id ~S is registered."
                     (unknown-provider-id condition))))
  (:documentation "Signaled when a provider id is not present in the registry."))

(define-condition duplicate-provider (llm-error)
  ((provider-id :initarg :provider-id
                :reader duplicate-provider-id))
  (:report (lambda (condition stream)
             (format stream "A provider with id ~S is already registered."
                     (duplicate-provider-id condition))))
  (:documentation "Signaled when registering a provider whose id is already registered."))

(define-condition provider-error (llm-error)
  ((provider-id :initarg :provider-id
                :initform nil
                :reader provider-error-provider-id)
   (message :initarg :message
            :initform "Provider error."
            :reader provider-error-message)
   (cause :initarg :cause
          :initform nil
          :reader provider-error-cause)
   (status-code :initarg :status-code
                :initform nil
                :reader provider-error-status-code)
   (kind :initarg :kind
         :initform nil
         :reader %provider-error-kind)
   (code :initarg :code
         :initform nil
         :reader %provider-error-code)
   (request-id :initarg :request-id
               :initform nil
               :reader provider-error-request-id))
  (:report (lambda (condition stream)
             (format stream "Provider ~S error~@[ [~A]~]: ~A~@[ (status ~D)~]~@[ (request ~A)~]"
                     (provider-error-provider-id condition)
                     (provider-error-code condition)
                     (provider-error-message condition)
                     (provider-error-status-code condition)
                     (provider-error-request-id condition))))
  (:documentation "Canonical base condition for failures originating from an LLM provider.

KIND classifies the failure, CODE is a stable provider-neutral failure code
(keyword or string), and REQUEST-ID is the provider correlation id when known."))

(defun %default-provider-error-kind (condition)
  (cond
    ((typep condition 'provider-timeout-error) :timeout)
    ((typep condition 'provider-rate-limit-error) :rate-limit)
    ((typep condition 'provider-transient-error) :transient)
    ((typep condition 'provider-authentication-error) :authentication)
    ((typep condition 'provider-context-overflow-error) :context-overflow)
    ((typep condition 'provider-invalid-request-error) :invalid-request)
    ((typep condition 'provider-response-error) :response)
    ((typep condition 'provider-unexpected-error) :unexpected)
    (t :generic)))

(defun provider-error-kind (condition)
  "Return the structured failure kind for CONDITION, deriving a default from its class."
  (check-type condition provider-error)
  (or (%provider-error-kind condition)
      (%default-provider-error-kind condition)))

(defun provider-error-code (condition)
  "Return the structured failure code for CONDITION, defaulting to its kind."
  (check-type condition provider-error)
  (or (%provider-error-code condition)
      (provider-error-kind condition)))

(defmethod initialize-instance :after ((condition provider-error) &key)
  (let ((kind (provider-error-kind condition))
        (code (provider-error-code condition))
        (request-id (provider-error-request-id condition)))
    (unless (or (null kind) (keywordp kind))
      (error 'invalid-stream-event
             :reason (format nil "Provider error kind must be NIL or a keyword, got ~S." kind)))
    (unless (or (null code)
                (keywordp code)
                (and (stringp code) (plusp (length code))))
      (error 'invalid-stream-event
             :reason (format nil "Provider error code must be NIL, a keyword, or a non-empty string, got ~S."
                             code)))
    (unless (or (null request-id)
                (and (stringp request-id) (plusp (length request-id))))
      (error 'invalid-stream-event
             :reason (format nil "Provider error request id must be NIL or a non-empty string, got ~S."
                             request-id)))
    (unless kind
      (setf kind (%default-provider-error-kind condition)
            (slot-value condition 'kind) kind))
    (unless code
      (setf (slot-value condition 'code) kind))))

(define-condition provider-timeout-error (provider-error)
  ()
  (:documentation "Signaled when a provider operation exceeds its timeout."))

(define-condition provider-rate-limit-error (provider-error)
  ((retry-after :initarg :retry-after
                :initform nil
                :reader provider-rate-limit-error-retry-after))
  (:documentation "Signaled when a provider rejects a request due to rate limiting."))

(define-condition provider-transient-error (provider-error)
  ()
  (:documentation "Signaled for retryable transport or server-side failures."))

(define-condition provider-authentication-error (provider-error)
  ()
  (:documentation "Signaled when provider credentials are missing or rejected."))

(define-condition provider-invalid-request-error (provider-error)
  ()
  (:documentation "Signaled when a provider rejects the request as invalid."))

(define-condition provider-context-overflow-error (provider-invalid-request-error)
  ()
  (:documentation "Signaled when a provider rejects a request because the model context window is exceeded."))

(define-condition provider-response-error (provider-error)
  ()
  (:documentation "Signaled when a provider returns a malformed or invalid response."))

(define-condition provider-unexpected-error (provider-error)
  ()
  (:documentation "Signaled when a provider operation fails with a non-provider error."))

(define-condition invalid-recorded-fixture (llm-error)
  ((reason :initarg :reason
           :reader invalid-recorded-fixture-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid recorded provider fixture: ~A"
                     (invalid-recorded-fixture-reason condition))))
  (:documentation "Signaled when a recorded provider fixture is malformed or unsupported."))

(define-condition recorded-replay-mismatch (llm-error)
  ((reason :initarg :reason
           :reader recorded-replay-mismatch-reason))
  (:report (lambda (condition stream)
             (format stream "Recorded provider replay mismatch: ~A"
                     (recorded-replay-mismatch-reason condition))))
  (:documentation "Signaled when a replay provider receives a different request or operation than recorded."))

(define-condition recorded-replay-exhausted (llm-error)
  ((reason :initarg :reason
           :reader recorded-replay-exhausted-reason))
  (:report (lambda (condition stream)
             (format stream "Recorded provider replay exhausted: ~A"
                     (recorded-replay-exhausted-reason condition))))
  (:documentation "Signaled when a replay provider has no remaining recorded calls."))


(define-condition llm-stream-cancelled (llm-error)
  ((provider-id :initarg :provider-id
                :initform nil
                :reader llm-stream-cancelled-provider-id)
   (reason :initarg :reason
           :initform "Stream was cancelled."
           :reader llm-stream-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Provider ~S stream cancelled: ~A"
                     (llm-stream-cancelled-provider-id condition)
                     (llm-stream-cancelled-reason condition))))
  (:documentation "Signaled when a stream is cancelled cooperatively or ends aborted."))

(define-condition provider-adapter-error (llm-error)
  ((reason :initarg :reason
           :reader provider-adapter-error-reason))
  (:report (lambda (condition stream)
             (format stream "Provider adapter error: ~A"
                     (provider-adapter-error-reason condition))))
  (:documentation "Base condition for concrete provider adapter and credential errors."))

(define-condition invalid-provider-config (provider-adapter-error)
  ()
  (:documentation "Signaled when a concrete provider configuration is invalid."))

(define-condition invalid-model-route (invalid-provider-config)
  ()
  (:documentation "Signaled when a model route/fallback configuration is invalid."))


(define-condition model-gateway-error (llm-error)
  ((reason :initarg :reason
           :reader model-gateway-error-reason)
   (code :initarg :code
         :initform :gateway-error
         :reader model-gateway-error-code))
  (:report (lambda (condition stream)
             (format stream "Model gateway error~@[ [~A]~]: ~A"
                     (model-gateway-error-code condition)
                     (model-gateway-error-reason condition))))
  (:documentation "Signaled for invalid model gateway configuration or lifecycle use."))

(define-condition model-capability-error (provider-invalid-request-error)
  ((feature :initarg :feature
            :initform nil
            :reader model-capability-error-feature)
   (model :initarg :model
          :initform nil
          :reader model-capability-error-model))
  (:report (lambda (condition stream)
             (format stream "Model capability error for ~S~@[ feature ~S~]: ~A"
                     (model-capability-error-model condition)
                     (model-capability-error-feature condition)
                     (provider-error-message condition))))
  (:documentation "Signaled when a model capability rejects a requested feature or bound."))

(define-condition model-request-budget-error (provider-invalid-request-error)
  ((budget-kind :initarg :budget-kind
                :initform nil
                :reader model-request-budget-error-kind)
   (limit :initarg :limit
          :initform nil
          :reader model-request-budget-error-limit)
   (observed :initarg :observed
             :initform nil
             :reader model-request-budget-error-observed))
  (:report (lambda (condition stream)
             (format stream "Model request budget exceeded (~A): observed ~A limit ~A"
                     (model-request-budget-error-kind condition)
                     (model-request-budget-error-observed condition)
                     (model-request-budget-error-limit condition))))
  (:documentation "Signaled when a gateway token budget rejects a request."))

(define-condition model-request-cancelled (provider-error)
  ()
  (:documentation "Signaled when a model request observes cooperative cancellation."))
