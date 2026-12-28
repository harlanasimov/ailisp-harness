(in-package #:ailh-identity)

(define-condition identity-error (harness-error)
  ((reason :initarg :reason
           :initform nil
           :reader identity-error-reason))
  (:report (lambda (condition stream)
             (format stream "Identity error: ~A"
                     (or (identity-error-reason condition)
                         "identity operation failed"))))
  (:documentation "Base condition for RFC-0023 identity, tenant, delegation,
trust, and federation failures."))

(define-condition identity-not-found (identity-error)
  ((identity-id :initarg :identity-id
                :initform nil
                :reader identity-not-found-identity-id))
  (:report (lambda (condition stream)
             (format stream "Identity ~S was not found."
                     (identity-not-found-identity-id condition))))
  (:documentation "Signaled when an identity id is unknown to the registry."))

(define-condition identity-invalid (identity-error)
  ((detail :initarg :detail
           :initform nil
           :reader identity-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid identity: ~A"
                     (or (identity-invalid-reason condition)
                         (identity-error-reason condition)
                         "invalid identity operation"))))
  (:documentation "Signaled when an identity record or operation is malformed."))

(define-condition identity-expired (identity-error)
  ((identity-id :initarg :identity-id
                :initform nil
                :reader identity-expired-identity-id)
   (expires-at :initarg :expires-at
               :initform nil
               :reader identity-expired-at))
  (:report (lambda (condition stream)
             (format stream "Identity ~S expired at ~A."
                     (identity-expired-identity-id condition)
                     (identity-expired-at condition))))
  (:documentation "Signaled when an identity has passed its expiry."))

(define-condition identity-revoked (identity-error)
  ((identity-id :initarg :identity-id
                :initform nil
                :reader identity-revoked-identity-id))
  (:report (lambda (condition stream)
             (format stream "Identity ~S has been revoked."
                     (identity-revoked-identity-id condition))))
  (:documentation "Signaled when a revoked identity is used."))

(define-condition identity-credential-invalid (identity-error)
  ((credential-id :initarg :credential-id
                  :initform nil
                  :reader identity-credential-invalid-credential-id))
  (:report (lambda (condition stream)
             (format stream "Identity credential ~S is invalid: ~A"
                     (identity-credential-invalid-credential-id condition)
                     (or (identity-error-reason condition)
                         "credential validation failed"))))
  (:documentation "Signaled when a credential record or reference is malformed
or no longer valid."))

(define-condition identity-authentication-failed (identity-error)
  ((provider-id :initarg :provider-id
                :initform nil
                :reader identity-authentication-failed-provider-id))
  (:report (lambda (condition stream)
             (format stream "Authentication failed~@[ via provider ~S~]: ~A"
                     (identity-authentication-failed-provider-id condition)
                     (or (identity-error-reason condition)
                         "credential rejected"))))
  (:documentation "Signaled when an authentication provider rejects a
credential or cannot verify it."))

(define-condition principal-not-found (identity-error)
  ((principal-id :initarg :principal-id
                 :initform nil
                 :reader principal-not-found-principal-id))
  (:report (lambda (condition stream)
             (format stream "Principal ~S was not found."
                     (principal-not-found-principal-id condition))))
  (:documentation "Signaled when a principal id is unknown."))

(define-condition principal-disabled (identity-error)
  ((principal-id :initarg :principal-id
                 :initform nil
                 :reader principal-disabled-principal-id))
  (:report (lambda (condition stream)
             (format stream "Principal ~S is disabled or revoked."
                     (principal-disabled-principal-id condition))))
  (:documentation "Signaled when a disabled principal attempts an operation."))

(define-condition principal-tenant-mismatch (identity-error)
  ((principal-id :initarg :principal-id
                 :initform nil
                 :reader principal-tenant-mismatch-principal-id)
   (expected-tenant-id :initarg :expected-tenant-id
                       :initform nil
                       :reader principal-tenant-mismatch-expected)
   (actual-tenant-id :initarg :actual-tenant-id
                     :initform nil
                     :reader principal-tenant-mismatch-actual))
  (:report (lambda (condition stream)
             (format stream "Principal ~S tenant ~S does not match expected ~S."
                     (principal-tenant-mismatch-principal-id condition)
                     (principal-tenant-mismatch-actual condition)
                     (principal-tenant-mismatch-expected condition))))
  (:documentation "Signaled when principal and request tenant contexts disagree."))

(define-condition tenant-not-found (identity-error)
  ((tenant-id :initarg :tenant-id
              :initform nil
              :reader tenant-not-found-tenant-id))
  (:report (lambda (condition stream)
             (format stream "Tenant ~S was not found."
                     (tenant-not-found-tenant-id condition))))
  (:documentation "Signaled when a tenant id is unknown."))

(define-condition tenant-disabled (identity-error)
  ((tenant-id :initarg :tenant-id
              :initform nil
              :reader tenant-disabled-tenant-id))
  (:report (lambda (condition stream)
             (format stream "Tenant ~S is disabled, suspended, or revoked."
                     (tenant-disabled-tenant-id condition))))
  (:documentation "Signaled when a disabled tenant attempts an operation."))

(define-condition tenant-context-invalid (identity-error)
  ((detail :initarg :detail
           :initform nil
           :reader tenant-context-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tenant context: ~A"
                     (or (tenant-context-invalid-reason condition)
                         (identity-error-reason condition)
                         "tenant context validation failed"))))
  (:documentation "Signaled when a tenant context is malformed or was not
created by a trusted system."))

(define-condition tenant-isolation-violation (identity-error)
  ((tenant-id :initarg :tenant-id
              :initform nil
              :reader tenant-isolation-violation-tenant-id)
   (resource-tenant-id :initarg :resource-tenant-id
                       :initform nil
                       :reader tenant-isolation-violation-resource-tenant-id))
  (:report (lambda (condition stream)
             (format stream "Tenant isolation violation: context tenant ~S cannot access resource tenant ~S."
                     (tenant-isolation-violation-tenant-id condition)
                     (tenant-isolation-violation-resource-tenant-id condition))))
  (:documentation "Signaled when a cross-tenant access is not explicitly
authorized by policy."))

(define-condition delegation-invalid (identity-error)
  ((detail :initarg :detail
           :initform nil
           :reader delegation-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid delegation: ~A"
                     (or (delegation-invalid-reason condition)
                         (identity-error-reason condition)
                         "delegation validation failed"))))
  (:documentation "Signaled when a delegation object or chain is malformed."))

(define-condition delegation-not-permitted (delegation-invalid)
  ()
  (:report (lambda (condition stream)
             (format stream "Delegation is not permitted: ~A"
                     (or (delegation-invalid-reason condition)
                         (identity-error-reason condition)
                         "delegation denied"))))
  (:documentation "Signaled when a delegator or capability disallows delegation."))

(define-condition delegation-depth-exceeded (delegation-invalid)
  ()
  (:documentation "Signaled when a delegation chain exceeds max-depth."))

(define-condition delegation-scope-exceeded (delegation-invalid)
  ()
  (:documentation "Signaled when delegation would broaden capability scope."))

(define-condition delegation-revoked (delegation-invalid)
  ((delegation-id :initarg :delegation-id
                  :initform nil
                  :reader delegation-revoked-delegation-id)
   (ancestor-id :initarg :ancestor-id
                :initform nil
                :reader delegation-revoked-ancestor-id))
  (:report (lambda (condition stream)
             (format stream "Delegation ~S is revoked~@[ by ancestor ~S~]."
                     (delegation-revoked-delegation-id condition)
                     (delegation-revoked-ancestor-id condition))))
  (:documentation "Signaled when a delegation or one of its ancestors is revoked."))

(define-condition delegation-chain-invalid (delegation-invalid)
  ()
  (:documentation "Signaled when a delegation chain has a missing or cyclic hop."))

(define-condition trust-evaluation-failed (identity-error)
  ()
  (:documentation "Signaled when trust evaluation cannot produce a result."))

(define-condition trust-insufficient (identity-error)
  ()
  (:documentation "Signaled when a trust decision does not satisfy policy."))

(define-condition trust-revoked (identity-error)
  ((subject-id :initarg :subject-id
               :initform nil
               :reader trust-revoked-subject-id))
  (:report (lambda (condition stream)
             (format stream "Trust for subject ~S has been revoked."
                     (trust-revoked-subject-id condition))))
  (:documentation "Signaled when trust has been revoked for a subject."))

(define-condition trust-evidence-invalid (identity-error)
  ((evidence-id :initarg :evidence-id
                :initform nil
                :reader trust-evidence-invalid-evidence-id))
  (:report (lambda (condition stream)
             (format stream "Trust evidence ~S is invalid: ~A"
                     (trust-evidence-invalid-evidence-id condition)
                     (or (identity-error-reason condition)
                         "invalid evidence"))))
  (:documentation "Signaled when trust evidence lacks source, validity, or
verification metadata."))

(define-condition federation-invalid (identity-error)
  ((detail :initarg :detail
           :initform nil
           :reader federation-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid identity federation: ~A"
                     (or (federation-invalid-reason condition)
                         (identity-error-reason condition)
                         "federation validation failed"))))
  (:documentation "Signaled when federation or mapping configuration is invalid."))

(define-condition federation-untrusted (federation-invalid)
  ()
  (:documentation "Signaled when a federation is not verified or has been revoked."))

(define-condition federation-issuer-mismatch (federation-invalid)
  ((expected-issuer :initarg :expected-issuer
                    :initform nil
                    :reader federation-issuer-mismatch-expected)
   (actual-issuer :initarg :actual-issuer
                  :initform nil
                  :reader federation-issuer-mismatch-actual))
  (:report (lambda (condition stream)
             (format stream "Federation issuer mismatch: expected ~S, got ~S."
                     (federation-issuer-mismatch-expected condition)
                     (federation-issuer-mismatch-actual condition))))
  (:documentation "Signaled when an external issuer does not match the
federation configuration."))

(defun identity-condition-id (condition)
  "Return the best available subject id carried by CONDITION."
  (cond
    ((typep condition 'identity-not-found)
     (identity-not-found-identity-id condition))
    ((typep condition 'principal-not-found)
     (principal-not-found-principal-id condition))
    ((typep condition 'tenant-not-found)
     (tenant-not-found-tenant-id condition))
    ((typep condition 'delegation-revoked)
     (delegation-revoked-delegation-id condition))
    ((typep condition 'trust-evidence-invalid)
     (trust-evidence-invalid-evidence-id condition))
    (t nil)))

(defun identity-condition-reason (condition)
  "Return the human-readable reason carried by CONDITION."
  (check-type condition identity-error)
  (identity-error-reason condition))
