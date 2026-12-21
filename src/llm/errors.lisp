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

(defun make-provider-error (kind provider-id &key message cause status-code retry-after)
  "Create and return a provider error condition of KIND for PROVIDER-ID.

KIND is one of :TIMEOUT, :RATE-LIMIT, :TRANSIENT, :AUTHENTICATION,
:INVALID-REQUEST, :CONTEXT-OVERFLOW, :RESPONSE, or :UNEXPECTED. Any other keyword produces a
generic PROVIDER-ERROR."
  (check-type provider-id (and symbol (not null)))
  (let ((message (or message
                     (format nil "Provider ~S reported ~A error." provider-id kind)))
        (status-code status-code))
    (case kind
      (:timeout
       (make-condition 'provider-timeout-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (:rate-limit
       (make-condition 'provider-rate-limit-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code
                       :retry-after retry-after))
      (:transient
       (make-condition 'provider-transient-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (:authentication
       (make-condition 'provider-authentication-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (:invalid-request
       (make-condition 'provider-invalid-request-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (:context-overflow
       (make-condition 'provider-context-overflow-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (:response
       (make-condition 'provider-response-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (:unexpected
       (make-condition 'provider-unexpected-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code))
      (otherwise
       (make-condition 'provider-error
                       :provider-id provider-id
                       :message message
                       :cause cause
                       :status-code status-code)))))

(defun map-provider-status (provider-id status-code &key message cause retry-after)
  "Map HTTP-style STATUS-CODE for PROVIDER-ID to a canonical provider condition.

The returned condition is not signaled. 408 and 504 map to timeout, 429 to
rate limit, other 5xx to transient, 401/403 to authentication, 413 to context
overflow, other 4xx to invalid request, and remaining codes to a generic
provider error."
  (check-type provider-id (and symbol (not null)))
  (check-type status-code integer)
  (let ((message (or message
                     (format nil "Provider ~S returned HTTP status ~D."
                             provider-id status-code))))
    (cond
      ((member status-code '(408 504))
       (make-provider-error :timeout provider-id
                            :message message :cause cause :status-code status-code))
      ((= status-code 429)
       (make-provider-error :rate-limit provider-id
                            :message message :cause cause :status-code status-code
                            :retry-after retry-after))
      ((<= 500 status-code 599)
       (make-provider-error :transient provider-id
                            :message message :cause cause :status-code status-code))
      ((member status-code '(401 403))
       (make-provider-error :authentication provider-id
                            :message message :cause cause :status-code status-code))
      ((= status-code 413)
       (make-provider-error :context-overflow provider-id
                            :message message :cause cause :status-code status-code))
      ((<= 400 status-code 499)
       (make-provider-error :invalid-request provider-id
                            :message message :cause cause :status-code status-code))
      (t
       (make-provider-error :generic provider-id
                            :message message :cause cause :status-code status-code)))))
