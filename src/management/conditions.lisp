(in-package #:ailh-management)

(define-condition management-error (harness-error)
  ((reason :initarg :reason :reader management-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (management-error-reason condition))))
  (:documentation "Base condition for plugin management operations."))

(define-condition invalid-plugin-store (management-error)
  ()
  (:documentation "Signaled for invalid local plugin store operations."))

(define-condition plugin-store-error (management-error)
  ((plugin-id :initarg :plugin-id :initform nil :reader plugin-store-error-plugin-id))
  (:documentation "Signaled when a plugin store operation fails."))
