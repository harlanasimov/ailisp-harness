(in-package #:lisp-harness.llm)

(defclass <retry-policy> ()
  ((max-attempts :initarg :max-attempts
                 :reader retry-policy-max-attempts)
   (base-delay :initarg :base-delay
               :reader retry-policy-base-delay)
   (max-delay :initarg :max-delay
              :reader retry-policy-max-delay)
   (multiplier :initarg :multiplier
               :reader retry-policy-multiplier))
  (:documentation "Deterministic exponential backoff policy for retryable provider errors."))

(defun make-retry-policy (&key (max-attempts 3) (base-delay 0.1) (max-delay 5.0) (multiplier 2.0))
  "Create and validate a <RETRY-POLICY>.

MAX-ATTEMPTS is the total number of attempts (including the first) and must be
a positive integer. BASE-DELAY and MAX-DELAY are non-negative seconds.
MULTIPLIER must be a real >= 1."
  (flet ((invalid (reason)
           (error 'invalid-retry-policy :reason reason)))
    (unless (and (integerp max-attempts) (>= max-attempts 1))
      (invalid (format nil "Max attempts must be a positive integer, got ~S." max-attempts)))
    (unless (and (realp base-delay) (>= base-delay 0))
      (invalid (format nil "Base delay must be a non-negative real, got ~S." base-delay)))
    (unless (and (realp max-delay) (>= max-delay 0))
      (invalid (format nil "Max delay must be a non-negative real, got ~S." max-delay)))
    (unless (and (realp multiplier) (>= multiplier 1))
      (invalid (format nil "Multiplier must be a real >= 1, got ~S." multiplier))))
  (make-instance '<retry-policy>
                 :max-attempts max-attempts
                 :base-delay base-delay
                 :max-delay max-delay
                 :multiplier multiplier))

(defun retry-policy-delay (policy attempt)
  "Return the backoff delay in seconds after failed ATTEMPT (1-based)."
  (check-type policy <retry-policy>)
  (unless (and (integerp attempt) (>= attempt 1))
    (error 'invalid-retry-policy
           :reason (format nil "Attempt must be a positive integer, got ~S." attempt)))
  (min (retry-policy-max-delay policy)
       (* (retry-policy-base-delay policy)
          (expt (retry-policy-multiplier policy) (1- attempt)))))

#+sbcl
(defun call-with-timeout (timeout function provider-id)
  "Call FUNCTION with an optional per-attempt TIMEOUT in seconds.

On SBCL, expiry is mapped to PROVIDER-TIMEOUT-ERROR for PROVIDER-ID."
  (check-type timeout (or null (real (0))))
  (check-type function function)
  (if (null timeout)
      (funcall function)
      (handler-case
          (sb-ext:with-timeout timeout
            (funcall function))
        (sb-ext:timeout ()
          (error 'provider-timeout-error
                 :provider-id provider-id
                 :code :timeout
                 :message (format nil "Provider ~S timed out after ~A second~:P."
                                  provider-id timeout))))))

#-sbcl
(defun call-with-timeout (timeout function provider-id)
  "Call FUNCTION with an optional TIMEOUT.

On implementations other than SBCL timeout enforcement is not available and
FUNCTION is called directly."
  (declare (ignore provider-id))
  (check-type timeout (or null (real (0))))
  (check-type function function)
  (funcall function))

(defun call-with-retry (provider-id operation &key
                        (policy (make-retry-policy))
                        timeout
                        (sleep-function #'sleep)
                        on-retry)
  "Invoke zero-argument OPERATION with timeout and retry handling for PROVIDER-ID.

Each attempt is bounded by TIMEOUT when non-NIL. Retryable provider errors are
retried up to RETRY-POLICY-MAX-ATTEMPTS total attempts with exponential backoff;
rate-limit errors may extend the delay via RETRY-AFTER. SLEEP-FUNCTION receives
positive delays (inject a no-op in tests). ON-RETRY, when supplied, is called
with (condition attempt delay) before sleeping. Non-provider errors are mapped
to PROVIDER-UNEXPECTED-ERROR."
  (check-type provider-id (and symbol (not null)))
  (check-type operation function)
  (check-type policy <retry-policy>)
  (check-type timeout (or null (real (0))))
  (check-type sleep-function (or null function))
  (check-type on-retry (or null function))
  (let ((max-attempts (retry-policy-max-attempts policy))
        (sleeper (or sleep-function #'sleep))
        (attempt 1))
    (loop
      (handler-case
          (return (call-with-timeout timeout operation provider-id))
        (provider-error (condition)
          (if (and (retryable-error-p condition)
                   (< attempt max-attempts))
              (let* ((policy-delay (retry-policy-delay policy attempt))
                     (retry-after (and (typep condition 'provider-rate-limit-error)
                                       (let ((value (provider-rate-limit-error-retry-after condition)))
                                         (and (realp value) (>= value 0) value))))
                     (delay (if retry-after
                                (max policy-delay retry-after)
                                policy-delay)))
                (when on-retry
                  (funcall on-retry condition attempt delay))
                (when (and (realp delay) (plusp delay))
                  (funcall sleeper delay))
                (incf attempt))
              (error condition)))
        (error (condition)
          (error (make-provider-error
                  :unexpected
                  provider-id
                  :code :unexpected
                  :message (format nil "Unexpected error from provider ~S: ~A"
                                   provider-id condition)
                  :cause condition)))))))
