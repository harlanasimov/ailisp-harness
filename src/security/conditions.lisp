(in-package #:lisp-harness.security)

(define-condition security-error (harness-error)
  ((reason :initarg :reason
           :reader security-error-reason))
  (:report (lambda (condition stream)
             (format stream "Security error: ~A" (security-error-reason condition))))
  (:documentation "Base condition for security manager and policy errors."))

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
