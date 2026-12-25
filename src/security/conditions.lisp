(in-package #:ailh-security)

(define-condition security-error (harness-error)
  ((reason :initarg :reason
           :reader security-error-reason))
  (:report (lambda (condition stream)
             (format stream "Security error: ~A" (security-error-reason condition))))
  (:documentation "Base condition for security manager and policy errors."))

(define-condition security-manager-missing (security-error)
  ()
  (:default-initargs :reason "No security manager is installed or injected for this operation.")
  (:report (lambda (condition stream)
             (format stream "Security manager missing: ~A"
                     (security-error-reason condition))))
  (:documentation "Signaled when a security-sensitive operation requires an explicit SECURITY-MANAGER."))

(define-condition invalid-security-request (security-error)
  ((reason :initarg :reason
           :reader invalid-security-request-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid security request: ~A"
                     (invalid-security-request-reason condition))))
  (:documentation "Signaled when a security request is malformed."))

(define-condition invalid-security-policy (security-error)
  ((reason :initarg :reason
           :reader invalid-security-policy-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid security policy: ~A"
                     (invalid-security-policy-reason condition))))
  (:documentation "Signaled when a security policy or manager registration is malformed."))

(define-condition invalid-policy-decision (security-error)
  ((reason :initarg :reason
           :reader invalid-policy-decision-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid policy decision: ~A"
                     (invalid-policy-decision-reason condition))))
  (:documentation "Signaled when a policy decision value is malformed."))

(define-condition invalid-security-approval-hook (security-error)
  ((reason :initarg :reason
           :reader invalid-security-approval-hook-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid security approval hook: ~A"
                     (invalid-security-approval-hook-reason condition))))
  (:documentation "Signaled when a security approval hook is malformed."))

(define-condition invalid-security-pipeline (security-error)
  ((reason :initarg :reason
           :reader invalid-security-pipeline-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid security decision pipeline: ~A"
                     (invalid-security-pipeline-reason condition))))
  (:documentation "Signaled when a security decision pipeline configuration or request is malformed."))

(define-condition capability-error (security-error)
  ((capability-id :initarg :capability-id
                  :initform nil
                  :reader capability-error-capability-id))
  (:report (lambda (condition stream)
             (format stream "Security capability error~@[ ~S~]: ~A"
                     (capability-error-capability-id condition)
                     (or (security-error-reason condition)
                         "capability operation failed"))))
  (:documentation "Base condition for capability lifecycle validation failures."))

(define-condition capability-invalid (capability-error)
  ()
  (:documentation "Signaled when a capability is unknown, malformed, or does not cover the request."))

(define-condition capability-denied (capability-invalid)
  ()
  (:documentation "Signaled when a capability does not authorize the requested subject/resource/action."))

(define-condition capability-expired (capability-error)
  ((expires-at :initarg :expires-at
               :initform nil
               :reader capability-expired-expires-at)
   (now :initarg :now
        :initform nil
        :reader capability-expired-now))
  (:report (lambda (condition stream)
             (format stream "Capability ~S expired at ~A (now ~A)"
                     (capability-error-capability-id condition)
                     (capability-expired-expires-at condition)
                     (capability-expired-now condition))))
  (:documentation "Signaled when a capability or an ancestor capability has expired."))

(define-condition capability-revoked (capability-error)
  ((revocation-reason :initarg :revocation-reason
                      :initform nil
                      :reader capability-revoked-revocation-reason)
   (revoked-at :initarg :revoked-at
               :initform nil
               :reader capability-revoked-revoked-at)
   (ancestor-id :initarg :ancestor-id
                :initform nil
                :reader capability-revoked-ancestor-id))
  (:report (lambda (condition stream)
             (format stream "Capability ~S has been revoked~@[ (ancestor ~S)~]: ~A"
                     (capability-error-capability-id condition)
                     (capability-revoked-ancestor-id condition)
                     (or (capability-revoked-revocation-reason condition)
                         (security-error-reason condition)
                         "revoked"))))
  (:documentation "Signaled when a capability or an ancestor capability has been revoked."))

(define-condition capability-delegation-denied (capability-error)
  ((decision :initarg :decision
             :initform nil
             :reader capability-delegation-denied-decision))
  (:documentation "Signaled when capability delegation would broaden authority or is not allowed."))

(defun capability-error-reason (condition)
  "Return the human-readable reason carried by CONDITION."
  (check-type condition capability-error)
  (security-error-reason condition))
