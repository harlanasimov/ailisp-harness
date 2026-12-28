(in-package #:ailh-llm)

(defparameter +retry-jitter-strategies+ '(:none :full :equal)
  "Supported RFC-0006 retry delay jitter strategies.")

(defclass retry-policy ()
  ((max-attempts :initarg :max-attempts
                 :reader retry-policy-max-attempts)
   (base-delay :initarg :base-delay
               :reader retry-policy-base-delay)
   (max-delay :initarg :max-delay
              :reader retry-policy-max-delay)
   (multiplier :initarg :multiplier
               :reader retry-policy-multiplier)
   (jitter :initarg :jitter
           :initform :none
           :reader retry-policy-jitter)
   (retryable-errors :initarg :retryable-errors
                     :initform nil
                     :reader retry-policy-retryable-errors)
   (respect-retry-after :initarg :respect-retry-after
                        :initform t
                        :reader retry-policy-respect-retry-after))
  (:documentation "RFC-0006 bounded exponential backoff retry policy for provider errors."))

(defun make-retry-policy (&key (max-attempts 3) (base-delay 0.1) (max-delay 5.0)
                               (multiplier 2.0) (jitter :none)
                               retryable-errors (respect-retry-after t))
  "Create and validate an RFC-0006 RETRY-POLICY.

MAX-ATTEMPTS is the total number of attempts (including the first) and must be
a positive integer. BASE-DELAY and MAX-DELAY are non-negative seconds.
MULTIPLIER must be a real >= 1. JITTER is one of :NONE, :FULL, or :EQUAL.
RETRYABLE-ERRORS, when non-NIL, restricts retries to model error categories or
provider error kinds in the list."
  (flet ((invalid (reason)
           (error 'invalid-retry-policy :reason reason)))
    (unless (and (integerp max-attempts) (>= max-attempts 1))
      (invalid (format nil "Max attempts must be a positive integer, got ~S." max-attempts)))
    (unless (and (realp base-delay) (>= base-delay 0))
      (invalid (format nil "Base delay must be a non-negative real, got ~S." base-delay)))
    (unless (and (realp max-delay) (>= max-delay 0))
      (invalid (format nil "Max delay must be a non-negative real, got ~S." max-delay)))
    (unless (and (realp multiplier) (>= multiplier 1))
      (invalid (format nil "Multiplier must be a real >= 1, got ~S." multiplier)))
    (unless (member jitter +retry-jitter-strategies+ :test #'eq)
      (invalid (format nil "Jitter must be one of ~S, got ~S." +retry-jitter-strategies+ jitter)))
    (unless (or (null retryable-errors)
                (and (listp retryable-errors)
                     (every #'keywordp retryable-errors)))
      (invalid (format nil "Retryable-errors must be NIL or a list of keywords, got ~S."
                       retryable-errors)))
    (unless (member respect-retry-after '(t nil))
      (invalid (format nil "Respect-retry-after must be T or NIL, got ~S." respect-retry-after))))
  (make-instance 'retry-policy
                 :max-attempts max-attempts
                 :base-delay base-delay
                 :max-delay max-delay
                 :multiplier multiplier
                 :jitter jitter
                 :retryable-errors retryable-errors
                 :respect-retry-after respect-retry-after))

(defun retry-policy-delay (policy attempt)
  "Return the deterministic backoff delay in seconds after failed ATTEMPT (1-based)."
  (check-type policy retry-policy)
  (unless (and (integerp attempt) (>= attempt 1))
    (error 'invalid-retry-policy
           :reason (format nil "Attempt must be a positive integer, got ~S." attempt)))
  (min (retry-policy-max-delay policy)
       (* (retry-policy-base-delay policy)
          (expt (retry-policy-multiplier policy) (1- attempt)))))

(defun retry-policy-jittered-delay (policy attempt &key (random-function #'random))
  "Return the backoff delay for ATTEMPT after applying POLICY's jitter strategy."
  (let ((delay (retry-policy-delay policy attempt)))
    (ecase (retry-policy-jitter policy)
      (:none delay)
      (:full (if (plusp delay)
                 (funcall random-function delay)
                 0))
      (:equal (if (plusp delay)
                  (+ (* 0.5 delay)
                     (funcall random-function (* 0.5 delay)))
                  0)))))

(defun %retryable-error-for-policy-p (condition policy)
  (and (retryable-error-p condition)
       (let ((allowed (retry-policy-retryable-errors policy)))
         (or (null allowed)
             (member (model-error-category condition) allowed :test #'eq)
             (member (provider-error-kind condition) allowed :test #'eq)))))

(defun call-with-timeout (timeout function provider-id)
  "Call FUNCTION with an optional per-attempt TIMEOUT in seconds.

Expiry is mapped to PROVIDER-TIMEOUT-ERROR for PROVIDER-ID."
  (check-type timeout (or null (real (0))))
  (check-type function function)
  (if (null timeout)
      (funcall function)
      (handler-case
          (call-with-platform-timeout timeout function)
        (platform-timeout ()
          (error 'provider-timeout-error
                 :provider-id provider-id
                 :code :timeout
                 :message (format nil "Provider ~S timed out after ~A second~:P."
                                  provider-id timeout))))))

(defun call-with-retry (provider-id operation &key
                        (policy (make-retry-policy))
                        timeout
                        (sleep-function #'sleep)
                        on-retry
                        retry-allowed-function)
  "Invoke zero-argument OPERATION with timeout and retry handling for PROVIDER-ID.

Each attempt is bounded by TIMEOUT when non-NIL. Retryable provider errors are
retried up to RETRY-POLICY-MAX-ATTEMPTS total attempts with exponential backoff;
rate-limit errors may extend the delay via RETRY-AFTER. SLEEP-FUNCTION receives
positive delays (inject a no-op in tests). ON-RETRY, when supplied, is called
with (condition attempt delay) before sleeping. Non-provider errors are mapped
to PROVIDER-UNEXPECTED-ERROR."
  (check-type provider-id (and symbol (not null)))
  (check-type operation function)
  (check-type policy retry-policy)
  (check-type timeout (or null (real (0))))
  (check-type sleep-function (or null function))
  (check-type on-retry (or null function))
  (check-type retry-allowed-function (or null function))
  (let ((max-attempts (retry-policy-max-attempts policy))
        (sleeper (or sleep-function #'platform-sleep))
        (attempt 1))
    (loop
      (handler-case
          (return (call-with-timeout timeout operation provider-id))
        (provider-error (condition)
          (if (and (%retryable-error-for-policy-p condition policy)
                   (or (null retry-allowed-function)
                       (funcall retry-allowed-function condition))
                   (< attempt max-attempts))
              (let* ((policy-delay (retry-policy-jittered-delay policy attempt))
                     (retry-after (and (retry-policy-respect-retry-after policy)
                                       (typep condition 'provider-rate-limit-error)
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
