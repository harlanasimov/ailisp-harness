(in-package #:ailh-skills)

;;; Skill model, registry, selection, and catalog conditions

(define-condition skill-error (harness-error)
  ()
  (:documentation "Base condition for skill model, registry, selection, and catalog errors."))

(define-condition skill-definition-invalid (skill-error)
  ((reason :initarg :reason
           :reader skill-definition-invalid-reason
           :reader invalid-skill-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill: ~A"
                     (skill-definition-invalid-reason condition))))
  (:documentation "Signaled when a skill definition is malformed."))

(define-condition invalid-skill (skill-definition-invalid)
  ()
  (:documentation "Historical subtype of SKILL-DEFINITION-INVALID."))

(define-condition skill-version-conflict (skill-error)
  ((skill-id :initarg :skill-id
             :reader skill-version-conflict-id
             :reader duplicate-skill-id))
  (:report (lambda (condition stream)
             (format stream "A skill with id ~S is already registered."
                     (skill-version-conflict-id condition))))
  (:documentation "Signaled when registering a duplicate skill version."))

(define-condition duplicate-skill (skill-version-conflict)
  ()
  (:documentation "Historical subtype of SKILL-VERSION-CONFLICT."))

(define-condition skill-not-found (skill-error)
  ((skill-id :initarg :skill-id
             :reader skill-not-found-id
             :reader unknown-skill-id))
  (:report (lambda (condition stream)
             (format stream "No skill with id ~S is registered."
                     (skill-not-found-id condition))))
  (:documentation "Signaled when resolving a skill id that is not registered."))

(define-condition unknown-skill (skill-not-found)
  ()
  (:documentation "Historical subtype of SKILL-NOT-FOUND."))

(define-condition skill-registry-missing (skill-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No skill registry is available.")))
  (:documentation "Signaled when a skill registry is required but not available."))

(define-condition invalid-skill-descriptor (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-descriptor-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill descriptor: ~A"
                     (invalid-skill-descriptor-reason condition))))
  (:documentation "Signaled when a skill descriptor file is malformed."))

(define-condition skill-load-error (skill-error)
  ((pathname :initarg :pathname
             :reader skill-load-error-pathname)
   (reason :initarg :reason
           :reader skill-load-error-reason))
  (:report (lambda (condition stream)
             (format stream "Could not load skill from ~A: ~A"
                     (skill-load-error-pathname condition)
                     (skill-load-error-reason condition))))
  (:documentation "Signaled when a skill file cannot be read."))

(define-condition invalid-skill-selection (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-selection-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill selection request: ~A"
                     (invalid-skill-selection-reason condition))))
  (:documentation "Signaled when skill selection inputs are invalid."))


(define-condition skill-catalog-error (skill-error)
  ()
  (:documentation "Base condition for skill catalog and layer errors."))

(define-condition invalid-skill-layer (skill-catalog-error)
  ((reason :initarg :reason
           :reader invalid-skill-layer-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill layer: ~A"
                     (invalid-skill-layer-reason condition))))
  (:documentation "Signaled when a skill discovery layer is malformed."))


(define-condition invalid-skill-target (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-target-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill event target: ~A"
                     (invalid-skill-target-reason condition))))
  (:documentation "Signaled when a skill helper receives an invalid event target."))

(define-condition skill-not-active (skill-error)
  ((skill-id :initarg :skill-id :reader skill-not-active-id)
   (status :initarg :status :reader skill-not-active-status)
   (reason :initarg :reason :reader skill-not-active-reason))
  (:report (lambda (condition stream)
             (format stream "Skill ~S is ~S: ~A"
                     (skill-not-active-id condition)
                     (skill-not-active-status condition)
                     (skill-not-active-reason condition)))))

(define-condition skill-incompatible (skill-error)
  ((skill-id :initarg :skill-id :reader skill-incompatible-id)
   (reason :initarg :reason :reader skill-incompatible-reason))
  (:report (lambda (condition stream)
             (format stream "Skill ~S is incompatible: ~A"
                     (skill-incompatible-id condition)
                     (skill-incompatible-reason condition)))))

(define-condition skill-dependency-unresolved (skill-error)
  ((skill-id :initarg :skill-id :initform nil
             :reader skill-dependency-unresolved-id
             :reader skill-requirements-unmet-id)
   (reason :initarg :reason :reader skill-dependency-unresolved-reason
           :reader skill-requirements-unmet-reason))
  (:report (lambda (condition stream)
             (format stream "Skill ~S requirements are unmet: ~A"
                     (skill-requirements-unmet-id condition)
                     (skill-requirements-unmet-reason condition)))))

(define-condition skill-requirements-unmet (skill-dependency-unresolved)
  ()
  (:documentation "Subtype of SKILL-DEPENDENCY-UNRESOLVED for unmet requirements."))

(define-condition capability-error (skill-error)
  ()
  (:documentation "Base condition for RFC-0022 capability composition and package errors."))

(define-condition invalid-capability-bundle (capability-error)
  ((reason :initarg :reason :reader invalid-capability-bundle-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid capability bundle: ~A"
                     (invalid-capability-bundle-reason condition)))))

(define-condition capability-dependency-conflict (capability-error)
  ((capability-id :initarg :capability-id :initform nil
                  :reader capability-dependency-conflict-id)
   (reason :initarg :reason :reader capability-dependency-conflict-reason))
  (:report (lambda (condition stream)
             (format stream "Capability dependency conflict~@[ for ~S~]: ~A"
                     (capability-dependency-conflict-id condition)
                     (capability-dependency-conflict-reason condition)))))

(define-condition capability-composition-invalid (capability-error)
  ((reason :initarg :reason :reader capability-composition-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid capability composition: ~A"
                     (capability-composition-invalid-reason condition)))))

(define-condition capability-permission-expansion (capability-error)
  ((capability-id :initarg :capability-id :initform nil
                  :reader capability-permission-expansion-id)
   (reason :initarg :reason :reader capability-permission-expansion-reason))
  (:report (lambda (condition stream)
             (format stream "Capability bundle expands permissions~@[ for ~S~]: ~A"
                     (capability-permission-expansion-id condition)
                     (capability-permission-expansion-reason condition)))))

(define-condition skill-package-error (capability-error)
  ()
  (:documentation "Base condition for RFC-0022 skill package and marketplace errors."))

(define-condition invalid-skill-package (skill-package-error)
  ((reason :initarg :reason :reader invalid-skill-package-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill package: ~A"
                     (invalid-skill-package-reason condition)))))

(define-condition package-integrity-failed (skill-package-error)
  ((package-id :initarg :package-id :initform nil
               :reader package-integrity-failed-id)
   (reason :initarg :reason :reader package-integrity-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Package integrity verification failed~@[ for ~S~]: ~A"
                     (package-integrity-failed-id condition)
                     (package-integrity-failed-reason condition)))))

(define-condition package-signature-invalid (skill-package-error)
  ((package-id :initarg :package-id :initform nil
               :reader package-signature-invalid-id)
   (reason :initarg :reason :reader package-signature-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Package signature verification failed~@[ for ~S~]: ~A"
                     (package-signature-invalid-id condition)
                     (package-signature-invalid-reason condition)))))

(define-condition package-revoked (skill-package-error)
  ((package-id :initarg :package-id :initform nil
               :reader package-revoked-id)
   (reason :initarg :reason :reader package-revoked-reason))
  (:report (lambda (condition stream)
             (format stream "Package ~S is revoked: ~A"
                     (package-revoked-id condition)
                     (package-revoked-reason condition)))))

(define-condition package-dependency-conflict (skill-package-error)
  ((package-id :initarg :package-id :initform nil
               :reader package-dependency-conflict-id)
   (dependency-id :initarg :dependency-id :initform nil
                  :reader package-dependency-conflict-dependency-id)
   (reason :initarg :reason :reader package-dependency-conflict-reason))
  (:report (lambda (condition stream)
             (format stream "Package dependency conflict~@[ for ~S~]~@[ on ~S~]: ~A"
                     (package-dependency-conflict-id condition)
                     (package-dependency-conflict-dependency-id condition)
                     (package-dependency-conflict-reason condition)))))

(define-condition package-not-found (skill-package-error)
  ((package-id :initarg :package-id :reader package-not-found-id)
   (version :initarg :version :initform nil :reader package-not-found-version))
  (:report (lambda (condition stream)
             (format stream "Package ~S~@[ version ~A~] was not found."
                     (package-not-found-id condition)
                     (package-not-found-version condition)))))



(define-condition package-incompatible (skill-package-error)
  ((package-id :initarg :package-id :initform nil
               :reader package-incompatible-id)
   (reason :initarg :reason :reader package-incompatible-reason))
  (:report (lambda (condition stream)
             (format stream "Package ~S is incompatible: ~A"
                     (package-incompatible-id condition)
                     (package-incompatible-reason condition)))))

(define-condition capability-authorization-denied (capability-error)
  ((capability :initarg :capability :initform nil
               :reader capability-authorization-denied-capability)
   (reason :initarg :reason
           :reader capability-authorization-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Capability authorization denied~@[ for ~S~]: ~A"
                     (capability-authorization-denied-capability condition)
                     (capability-authorization-denied-reason condition)))))

(define-condition capability-discovery-failed (capability-error)
  ((reason :initarg :reason :reader capability-discovery-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Capability discovery failed: ~A"
                     (capability-discovery-failed-reason condition)))))

(define-condition capability-version-unavailable (capability-error)
  ((capability :initarg :capability :initform nil
               :reader capability-version-unavailable-id)
   (reason :initarg :reason :reader capability-version-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Capability version unavailable~@[ for ~S~]: ~A"
                     (capability-version-unavailable-id condition)
                     (capability-version-unavailable-reason condition)))))

(define-condition capability-requirement-unsatisfied (capability-error)
  ((capability :initarg :capability :initform nil
               :reader capability-requirement-unsatisfied-id)
   (reason :initarg :reason
           :reader capability-requirement-unsatisfied-reason))
  (:report (lambda (condition stream)
             (format stream "Capability requirement unsatisfied~@[ for ~S~]: ~A"
                     (capability-requirement-unsatisfied-id condition)
                     (capability-requirement-unsatisfied-reason condition)))))

(define-condition package-authorization-denied (capability-authorization-denied)
  ((package-id :initarg :package-id :initform nil
               :reader package-authorization-denied-id))
  (:report (lambda (condition stream)
             (format stream "Package operation denied~@[ for ~S~]: ~A"
                     (package-authorization-denied-id condition)
                     (capability-authorization-denied-reason condition)))))

(defun package-authorization-denied-reason (condition)
  "Return the denial reason for PACKAGE-AUTHORIZATION-DENIED."
  (capability-authorization-denied-reason condition))
