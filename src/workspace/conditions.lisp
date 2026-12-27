(in-package #:ailh-workspace)

(define-condition workspace-domain-error (harness-error)
  ((reason :initarg :reason :reader workspace-domain-error-reason))
  (:report (lambda (condition stream)
             (format stream "Workspace domain error: ~A"
                     (workspace-domain-error-reason condition))))
  (:documentation "Base condition for RFC-0010 Workspace domain errors."))

(define-condition workspace-error (workspace-domain-error)
  ()
  (:documentation "Compatibility base condition for Workspace errors."))

(define-condition invalid-workspace (workspace-domain-error)
  ((reason :initarg :reason :reader invalid-workspace-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workspace: ~A"
                     (invalid-workspace-reason condition))))
  (:documentation "Signaled when a Workspace entity or specification is malformed."))

(define-condition unknown-workspace (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader unknown-workspace-workspace-id))
  (:report (lambda (condition stream)
             (format stream "Unknown workspace ~S."
                     (unknown-workspace-workspace-id condition))))
  (:documentation "Signaled when a Workspace id is not present in a store."))

(define-condition duplicate-workspace (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader duplicate-workspace-workspace-id))
  (:report (lambda (condition stream)
             (format stream "Workspace ~S already exists."
                     (duplicate-workspace-workspace-id condition))))
  (:documentation "Signaled when creating a Workspace with an existing id."))

(define-condition workspace-version-conflict (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader workspace-version-conflict-workspace-id)
   (expected-version :initarg :expected-version
                     :reader workspace-version-conflict-expected-version)
   (actual-version :initarg :actual-version
                   :reader workspace-version-conflict-actual-version))
  (:report (lambda (condition stream)
             (format stream "Workspace ~S version conflict: expected ~S, actual ~S."
                     (workspace-version-conflict-workspace-id condition)
                     (workspace-version-conflict-expected-version condition)
                     (workspace-version-conflict-actual-version condition))))
  (:documentation "Signaled when optimistic concurrency check fails."))

(define-condition invalid-workspace-transition (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader invalid-workspace-transition-workspace-id)
   (from :initarg :from :reader invalid-workspace-transition-from)
   (to :initarg :to :reader invalid-workspace-transition-to)
   (reason :initarg :reason :initform nil
           :reader invalid-workspace-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workspace transition for ~S: ~S -> ~S~@[ (~A)~]."
                     (invalid-workspace-transition-workspace-id condition)
                     (invalid-workspace-transition-from condition)
                     (invalid-workspace-transition-to condition)
                     (invalid-workspace-transition-reason condition))))
  (:documentation "Signaled when a Workspace lifecycle transition is invalid."))

(define-condition workspace-access-denied (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader workspace-access-denied-workspace-id)
   (action :initarg :action :reader workspace-access-denied-action)
   (reason :initarg :reason :reader workspace-access-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Workspace ~S access denied for ~S: ~A"
                     (workspace-access-denied-workspace-id condition)
                     (workspace-access-denied-action condition)
                     (workspace-access-denied-reason condition))))
  (:documentation "Signaled when authorization or ownership policy denies a Workspace operation."))

(define-condition workspace-retention-conflict (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader workspace-retention-conflict-workspace-id)
   (policy :initarg :policy :initform nil
           :reader workspace-retention-conflict-policy))
  (:report (lambda (condition stream)
             (format stream "Workspace ~S deletion is blocked by retention policy ~S."
                     (workspace-retention-conflict-workspace-id condition)
                     (workspace-retention-conflict-policy condition))))
  (:documentation "Signaled when Workspace deletion conflicts with retention or cleanup policy."))

(define-condition workspace-resource-error (workspace-domain-error)
  ((workspace-id :initarg :workspace-id
                 :reader workspace-resource-error-workspace-id)
   (reason :initarg :reason :reader workspace-resource-error-reason))
  (:report (lambda (condition stream)
             (format stream "Workspace ~S resource error: ~A"
                     (workspace-resource-error-workspace-id condition)
                     (workspace-resource-error-reason condition))))
  (:documentation "Signaled when a Workspace resource reference is malformed."))
