(in-package #:lisp-harness.llm.providers)

(define-condition invalid-credential-reference (provider-adapter-error)
  ()
  (:documentation "Signaled when a credential reference is malformed or used as a raw secret."))

(define-condition credential-not-found (provider-authentication-error)
  ((reference-label :initarg :reference-label
                    :initform nil
                    :reader credential-not-found-reference-label))
  (:report (lambda (condition stream)
             (format stream "Provider ~S credential not found~@[ for ~A~]: ~A"
                     (provider-error-provider-id condition)
                     (credential-not-found-reference-label condition)
                     (provider-error-message condition))))
  (:documentation "Signaled when a credential reference cannot be resolved to a non-empty secret.

Inherits PROVIDER-AUTHENTICATION-ERROR so callers may handle it as a canonical
authentication failure without inspecting or logging secret values."))

(define-condition credential-provider-missing (provider-adapter-error)
  ()
  (:documentation "Signaled when an operation requires an installed credential provider."))

(define-condition credential-provider-unavailable (provider-adapter-error)
  ()
  (:documentation "Signaled when the configured credential provider cannot resolve references."))
