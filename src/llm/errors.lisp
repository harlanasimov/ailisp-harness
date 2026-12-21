(in-package #:lisp-harness.llm)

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

(defun make-provider-error (kind provider-id &key message cause status-code retry-after
                                                    code request-id)
  "Create and return a provider error condition of KIND for PROVIDER-ID.

KIND is one of :TIMEOUT, :RATE-LIMIT, :TRANSIENT, :AUTHENTICATION,
:INVALID-REQUEST, :CONTEXT-OVERFLOW, :RESPONSE, or :UNEXPECTED. Any other keyword produces a
generic PROVIDER-ERROR. CODE (keyword/string) and REQUEST-ID are optional
structured failure metadata."
  (check-type provider-id (and symbol (not null)))
  (let* ((message (or message
                      (format nil "Provider ~S reported ~A error." provider-id kind)))
         (effective-kind (if (member kind '(:timeout :rate-limit :transient
                                             :authentication :invalid-request
                                             :context-overflow :response :unexpected)
                                            :test #'eq)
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
      (:timeout
       (apply #'make-condition 'provider-timeout-error common))
      (:rate-limit
       (apply #'make-condition 'provider-rate-limit-error
              :retry-after retry-after common))
      (:transient
       (apply #'make-condition 'provider-transient-error common))
      (:authentication
       (apply #'make-condition 'provider-authentication-error common))
      (:invalid-request
       (apply #'make-condition 'provider-invalid-request-error common))
      (:context-overflow
       (apply #'make-condition 'provider-context-overflow-error common))
      (:response
       (apply #'make-condition 'provider-response-error common))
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
      ((<= 500 status-code 599)
       (make-provider-error :transient provider-id
                            :message message :cause cause :status-code status-code
                            :code effective-code :request-id request-id))
      ((member status-code '(401 403))
       (make-provider-error :authentication provider-id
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
