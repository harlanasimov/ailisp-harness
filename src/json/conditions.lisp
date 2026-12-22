(in-package #:lisp-harness.json)

(define-condition json-error (harness-error)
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

(define-condition json-schema-error (harness-error)
  ((reason :initarg :reason
           :reader json-schema-error-reason))
  (:report (lambda (condition stream)
             (format stream "JSON schema error: ~A"
                     (json-schema-error-reason condition))))
  (:documentation "Signaled when JSON value/schema conversion or validation fails."))
