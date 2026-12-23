(in-package #:ailh-content)

(define-condition content-error (harness-error)
  ()
  (:documentation "Base condition for shared content, artifact, and attachment errors."))

(define-condition invalid-content-store (content-error)
  ((reason :initarg :reason
           :reader invalid-content-store-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid content store: ~A"
                     (invalid-content-store-reason condition))))
  (:documentation "Content store configuration or operation is invalid."))

(define-condition invalid-artifact (content-error)
  ((reason :initarg :reason
           :reader invalid-artifact-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid artifact: ~A"
                     (invalid-artifact-reason condition))))
  (:documentation "Artifact metadata, content, or identifier is invalid."))

(define-condition artifact-corrupt (invalid-artifact)
  ((locator :initarg :locator
            :initform nil
            :reader artifact-corrupt-locator))
  (:report (lambda (condition stream)
             (format stream "Corrupt artifact ~A: ~A"
                     (or (artifact-corrupt-locator condition) "(unknown)")
                     (invalid-artifact-reason condition))))
  (:documentation "Stored artifact bytes or metadata do not match the identity/digest contract."))

(define-condition artifact-not-found (content-error)
  ((locator :initarg :locator
            :reader artifact-not-found-locator))
  (:report (lambda (condition stream)
             (format stream "No artifact found for locator ~S."
                     (artifact-not-found-locator condition))))
  (:documentation "Requested stored artifact is not present in the content store."))

(define-condition invalid-spill-policy (content-error)
  ((reason :initarg :reason
           :reader invalid-spill-policy-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid spill policy: ~A"
                     (invalid-spill-policy-reason condition))))
  (:documentation "Content spill policy bounds or flags are invalid."))

(define-condition attachment-error (content-error)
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

(define-condition attachment-corrupt (invalid-attachment)
  ((locator :initarg :locator
            :initform nil
            :reader attachment-corrupt-locator))
  (:report (lambda (condition stream)
             (format stream "Corrupt attachment ~A: ~A"
                     (or (attachment-corrupt-locator condition) "(unknown)")
                     (attachment-error-reason condition))))
  (:documentation "Stored attachment metadata or bytes are missing, malformed, or fail digest checks."))

(define-condition attachment-not-found (attachment-error)
  ((locator :initarg :locator
            :initform nil
            :reader attachment-not-found-locator))
  (:report (lambda (condition stream)
             (format stream "Attachment not found: ~A"
                     (or (attachment-not-found-locator condition) "(unknown)"))))
  (:documentation "Signaled when an attachment locator/id is not present in the store."))
