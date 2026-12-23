(in-package #:ailh-management)

(define-condition management-error (harness-error)
  ((reason :initarg :reason :reader management-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (management-error-reason condition))))
  (:documentation "Base condition for management/profile/plugin operations."))

(define-condition invalid-management-profile (management-error)
  ((layer :initarg :layer :initform nil :reader invalid-management-profile-layer)
   (key :initarg :key :initform nil :reader invalid-management-profile-key)
   (source :initarg :source :initform nil :reader invalid-management-profile-source))
  (:documentation "Signaled for malformed, unsafe, or inconsistent profile layers."))

(define-condition invalid-plugin-store (management-error)
  ()
  (:documentation "Signaled for invalid local plugin store operations."))

(define-condition plugin-store-error (management-error)
  ((plugin-id :initarg :plugin-id :initform nil :reader plugin-store-error-plugin-id))
  (:documentation "Signaled when a plugin store operation fails."))

(define-condition management-health-error (management-error)
  ()
  (:documentation "Signaled when health reporting or reload cannot proceed."))
