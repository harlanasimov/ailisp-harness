(in-package #:lisp-harness.attachments)

(define-condition attachment-error (harness-error)
  ((reason :initarg :reason
           :reader attachment-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (attachment-error-reason condition))))
  (:documentation "Base condition for local attachment storage and validation."))

(define-condition invalid-attachment (attachment-error)
  ()
  (:documentation "Signaled when attachment bytes, media type, or metadata are invalid."))

(define-condition attachment-limit-exceeded (attachment-error)
  ()
  (:documentation "Signaled when an attachment violates configured size/count/total bounds."))

(define-condition attachment-not-found (attachment-error)
  ((locator :initarg :locator
            :initform nil
            :reader attachment-not-found-locator))
  (:report (lambda (condition stream)
             (format stream "Attachment not found: ~A"
                     (or (attachment-not-found-locator condition) "(unknown)"))))
  (:documentation "Signaled when an attachment locator/id is not present in the store."))
