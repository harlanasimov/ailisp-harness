(in-package #:ailh-llm)

(defmethod retryable-error-p (condition)
  (declare (ignore condition))
  nil)

(defmethod retryable-error-p ((condition provider-timeout-error))
  (declare (ignore condition))
  t)

(defmethod retryable-error-p ((condition provider-rate-limit-error))
  (declare (ignore condition))
  t)

(defmethod retryable-error-p ((condition provider-transient-error))
  (declare (ignore condition))
  t)

(defmethod retryable-error-p ((condition provider-transport-error))
  (declare (ignore condition))
  t)

(defmethod retryable-error-p ((condition provider-circuit-open))
  (declare (ignore condition))
  nil)

(defparameter +provider-error-kinds+
  '(:timeout :rate-limit :transient :authentication :authorization
    :invalid-request :unsupported-capability :context-overflow :context-length
    :response :parse-error :unexpected :provider-unavailable :server-error
    :transport :quota-exceeded :content-filter :cancelled :internal
    :provider-timeout :generic)
  "Provider error kinds accepted by MAKE-PROVIDER-ERROR.")

(defun make-provider-error (kind provider-id &key message cause status-code retry-after
                                                    code request-id)
  "Create and return a provider error condition of KIND for PROVIDER-ID.

KIND accepts legacy provider kinds (:TIMEOUT, :RATE-LIMIT, :TRANSIENT,
:AUTHENTICATION, :INVALID-REQUEST, :CONTEXT-OVERFLOW, :RESPONSE, :UNEXPECTED)
and RFC-0006 categories (for example :AUTHORIZATION, :QUOTA-EXCEEDED,
:PROVIDER-UNAVAILABLE, :SERVER-ERROR, :TRANSPORT, :CONTENT-FILTER,
:PARSE-ERROR, :INTERNAL). CODE and REQUEST-ID are optional structured metadata."
  (check-type provider-id (and symbol (not null)))
  (let* ((message (or message
                      (format nil "Provider ~S reported ~A error." provider-id kind)))
         (effective-kind (if (member kind +provider-error-kinds+ :test #'eq)
                             kind
                             :generic))
         (effective-code (or code effective-kind))
         (common (list :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code
                       :kind kind
                       :code effective-code
                       :request-id request-id)))
    (case kind
      ((:timeout :provider-timeout)
       (apply #'make-condition 'provider-timeout-error common))
      (:rate-limit
       (apply #'make-condition 'provider-rate-limit-error
              :retry-after retry-after common))
      (:quota-exceeded
       (apply #'make-condition 'provider-quota-exceeded-error
              :retry-after retry-after common))
      (:transient
       (apply #'make-condition 'provider-transient-error common))
      (:provider-unavailable
       (apply #'make-condition 'provider-unavailable-error common))
      (:server-error
       (apply #'make-condition 'provider-server-error common))
      (:authentication
       (apply #'make-condition 'provider-authentication-error common))
      (:authorization
       (apply #'make-condition 'provider-authorization-error common))
      (:invalid-request
       (apply #'make-condition 'provider-invalid-request-error common))
      (:unsupported-capability
       (apply #'make-condition 'provider-unsupported-capability-error common))
      (:context-overflow
       (apply #'make-condition 'provider-context-overflow-error common))
      (:context-length
       (apply #'make-condition 'provider-context-overflow-error common))
      (:response
       (apply #'make-condition 'provider-response-error common))
      (:parse-error
       (apply #'make-condition 'provider-parse-error common))
      (:transport
       (apply #'make-condition 'provider-transport-error common))
      (:content-filter
       (apply #'make-condition 'provider-content-filter-error common))
      (:cancelled
       (apply #'make-condition 'model-request-cancelled common))
      (:internal
       (apply #'make-condition 'provider-internal-error common))
      (:unexpected
       (apply #'make-condition 'provider-unexpected-error common))
      (otherwise
       (apply #'make-condition 'provider-error common)))))

(defun map-provider-status (provider-id status-code &key message cause retry-after
                                                       code request-id)
  "Map HTTP-style STATUS-CODE for PROVIDER-ID to a canonical provider condition.

The returned condition is not signaled. 408 and 504 map to timeout, 429 to
rate limit, other 5xx to transient, 401/403 to authentication, 413 to context
overflow, other 4xx to invalid request, and remaining codes to a generic
provider error. CODE defaults to an :HTTP-<status> keyword when not supplied."
  (check-type provider-id (and symbol (not null)))
  (check-type status-code integer)
  (let ((message (or message
                     (format nil "Provider ~S returned HTTP status ~D."
                             provider-id status-code)))
        (effective-code (or code (intern (format nil "HTTP-~D" status-code) :keyword))))
    (cond
      ((member status-code '(408 504))
       (make-provider-error :timeout provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((= status-code 429)
       (make-provider-error :rate-limit provider-id
                            :message message :cause cause :status-code status-code
                            :retry-after retry-after
                            :code effective-code :request-id request-id))
      ((= status-code 402)
       (make-provider-error :quota-exceeded provider-id
                            :message message :cause cause :status-code status-code
                            :retry-after retry-after
                            :code effective-code :request-id request-id))
      ((member status-code '(502 503 529))
       (make-provider-error :provider-unavailable provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((<= 500 status-code 599)
       (make-provider-error :server-error provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((= status-code 401)
       (make-provider-error :authentication provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((= status-code 403)
       (make-provider-error :authorization provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((= status-code 413)
       (make-provider-error :context-overflow provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((<= 400 status-code 499)
       (make-provider-error :invalid-request provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      (t
       (make-provider-error :generic provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id)))))
