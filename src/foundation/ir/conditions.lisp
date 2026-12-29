(in-package #:ailh-ir)

(define-condition tool-error (harness-error)
  ()
  (:documentation "Base condition for tool model/schema validation errors."))

(define-condition invalid-tool-call (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-call-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool call: ~A"
                     (invalid-tool-call-reason condition))))
  (:documentation "Signaled when a tool call has an invalid id, name, or arguments."))

(define-condition invalid-tool-parameter (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-parameter-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool parameter: ~A"
                     (invalid-tool-parameter-reason condition))))
  (:documentation "Signaled when a tool parameter declaration is invalid."))

(define-condition tool-definition-invalid (tool-error)
  ((reason :initarg :reason
           :reader tool-definition-invalid-reason
           :reader invalid-tool-definition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool definition: ~A"
                     (tool-definition-invalid-reason condition))))
  (:documentation "Signaled when a tool definition is malformed."))

(define-condition invalid-tool-definition (tool-definition-invalid)
  ()
  (:documentation "Historical subtype of TOOL-DEFINITION-INVALID."))
