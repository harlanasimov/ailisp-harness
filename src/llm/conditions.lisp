(in-package #:lisp-harness.llm)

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
                :reader provider-error-status-code))
  (:report (lambda (condition stream)
             (format stream "Provider ~S error: ~A~@[ (status ~D)~]"
                     (provider-error-provider-id condition)
                     (provider-error-message condition)
                     (provider-error-status-code condition))))
  (:documentation "Canonical base condition for failures originating from an LLM provider."))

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
