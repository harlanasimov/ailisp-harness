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

(define-condition artifact-domain-error (content-error)
  ((reason :initarg :reason :reader artifact-domain-error-reason))
  (:report (lambda (condition stream)
             (format stream "Artifact domain error: ~A"
                     (artifact-domain-error-reason condition))))
  (:documentation "Base condition for RFC-0010 Artifact registry errors."))

(define-condition unknown-artifact (artifact-domain-error)
  ((artifact-id :initarg :artifact-id :reader unknown-artifact-artifact-id))
  (:report (lambda (condition stream)
             (format stream "Unknown artifact ~S." (unknown-artifact-artifact-id condition))))
  (:documentation "Signaled when an Artifact metadata record is missing."))

(define-condition duplicate-artifact (artifact-domain-error)
  ((artifact-id :initarg :artifact-id :reader duplicate-artifact-artifact-id))
  (:report (lambda (condition stream)
             (format stream "Artifact ~S already exists."
                     (duplicate-artifact-artifact-id condition))))
  (:documentation "Signaled when creating an Artifact with an existing id."))

(define-condition invalid-artifact-transition (artifact-domain-error)
  ((artifact-id :initarg :artifact-id
                :reader invalid-artifact-transition-artifact-id)
   (from :initarg :from :reader invalid-artifact-transition-from)
   (to :initarg :to :reader invalid-artifact-transition-to)
   (reason :initarg :reason :initform nil
           :reader invalid-artifact-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid artifact transition for ~S: ~S -> ~S~@[ (~A)~]."
                     (invalid-artifact-transition-artifact-id condition)
                     (invalid-artifact-transition-from condition)
                     (invalid-artifact-transition-to condition)
                     (invalid-artifact-transition-reason condition))))
  (:documentation "Signaled when an Artifact lifecycle transition is invalid."))

(define-condition artifact-access-denied (artifact-domain-error)
  ((artifact-id :initarg :artifact-id
                :reader artifact-access-denied-artifact-id)
   (action :initarg :action :reader artifact-access-denied-action)
   (reason :initarg :reason :reader artifact-access-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Artifact ~S access denied for ~S: ~A"
                     (artifact-access-denied-artifact-id condition)
                     (artifact-access-denied-action condition)
                     (artifact-access-denied-reason condition))))
  (:documentation "Signaled when authorization/ownership policy denies an Artifact operation."))

(define-condition artifact-retention-conflict (artifact-domain-error)
  ((artifact-id :initarg :artifact-id
                :reader artifact-retention-conflict-artifact-id)
   (policy :initarg :policy :initform nil
           :reader artifact-retention-conflict-policy))
  (:report (lambda (condition stream)
             (format stream "Artifact ~S deletion is blocked by retention policy ~S."
                     (artifact-retention-conflict-artifact-id condition)
                     (artifact-retention-conflict-policy condition))))
  (:documentation "Signaled when Artifact deletion conflicts with retention metadata."))
