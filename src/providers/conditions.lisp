(in-package #:lisp-harness.providers)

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

(define-condition http-transport-unavailable (provider-adapter-error)
  ()
  (:documentation "Signaled when no HTTP transport executable is available."))

(define-condition http-transport-error (provider-adapter-error)
  ((kind :initarg :kind
         :initform :connection
         :reader http-transport-error-kind)
   (exit-code :initarg :exit-code
              :initform nil
              :reader http-transport-error-exit-code)
   (url :initarg :url
        :initform nil
        :reader http-transport-error-url)
   (message :initarg :message
            :initform "HTTP transport failed."
            :reader http-transport-error-message))
  (:report (lambda (condition stream)
             (format stream "HTTP transport error (~A)~@[ [exit ~D]~]: ~A"
                     (http-transport-error-kind condition)
                     (http-transport-error-exit-code condition)
                     (http-transport-error-message condition))))
  (:documentation "Signaled for HTTP transport failures such as timeouts, cancellation,
connection errors, and partial transfers. Messages must be redacted before
reaching user-visible diagnostics."))

(define-condition json-error (provider-adapter-error)
  ((position :initarg :position
             :initform nil
             :reader json-error-position)
   (message :initarg :message
            :initform "Invalid JSON."
            :reader json-error-message))
  (:report (lambda (condition stream)
             (format stream "JSON error~@[ at ~D~]: ~A"
                     (json-error-position condition)
                     (json-error-message condition))))
  (:documentation "Signaled when JSON parsing or encoding fails."))

(define-condition invalid-json (json-error)
  ()
  (:documentation "Signaled when JSON data is malformed."))
