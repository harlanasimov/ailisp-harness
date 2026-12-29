(in-package #:ailh-dsl)

;;; Structured RFC-0014 DSL conditions

(define-condition dsl-error (harness-error)
  ((reason :initarg :reason :initform nil :reader dsl-error-reason)
   (form :initarg :form :initform nil :reader dsl-error-form))
  (:report (lambda (condition stream)
             (format stream "DSL error~@[ in form ~S~]: ~A"
                     (dsl-error-form condition)
                     (or (dsl-error-reason condition)
                         "unspecified DSL failure"))))
  (:documentation "Base condition for DSL syntax, expansion, validation, compilation, and registration failures."))

(define-condition dsl-syntax-error (dsl-error) ()
  (:report (lambda (condition stream)
             (format stream "DSL syntax error~@[ in form ~S~]: ~A"
                     (dsl-error-form condition)
                     (or (dsl-error-reason condition)
                         "invalid DSL syntax"))))
  (:documentation "Signaled when DSL form syntax is malformed."))

(define-condition dsl-expansion-error (dsl-error) ()
  (:report (lambda (condition stream)
             (format stream "DSL expansion error~@[ in form ~S~]: ~A"
                     (dsl-error-form condition)
                     (or (dsl-error-reason condition)
                         "macro expansion failed"))))
  (:documentation "Signaled when a DSL macro cannot be expanded."))

(define-condition dsl-validation-error (dsl-error) ()
  (:report (lambda (condition stream)
             (format stream "DSL validation error~@[ in form ~S~]: ~A"
                     (dsl-error-form condition)
                     (or (dsl-error-reason condition)
                         "definition validation failed"))))
  (:documentation "Signaled when a DSL definition fails structural, dependency, or semantic validation."))

(define-condition dsl-compilation-error (dsl-error) ()
  (:report (lambda (condition stream)
             (format stream "DSL compilation error: ~A"
                     (or (dsl-error-reason condition)
                         "definition compilation failed"))))
  (:documentation "Signaled when a validated definition cannot be compiled."))

(define-condition dsl-registration-error (dsl-error) ()
  (:report (lambda (condition stream)
             (format stream "DSL registration error: ~A"
                     (or (dsl-error-reason condition)
                         "definition registration failed"))))
  (:documentation "Signaled when a definition cannot be registered in a DSL registry."))

(define-condition definition-not-found (dsl-error)
  ((kind :initarg :kind :initform nil :reader definition-not-found-kind)
   (id :initarg :id :initform nil :reader definition-not-found-id)
   (version :initarg :version :initform nil :reader definition-not-found-version))
  (:report (lambda (condition stream)
             (format stream "Definition ~S/~S~@[ version ~A~] was not found."
                     (definition-not-found-kind condition)
                     (definition-not-found-id condition)
                     (definition-not-found-version condition))))
  (:documentation "Signaled when a definition lookup or registry operation cannot find the requested definition."))

(define-condition definition-version-conflict (dsl-error)
  ((kind :initarg :kind :initform nil :reader definition-version-conflict-kind)
   (id :initarg :id :initform nil :reader definition-version-conflict-id)
   (version :initarg :version :initform nil :reader definition-version-conflict-version))
  (:report (lambda (condition stream)
             (format stream "Definition ~S/~S version ~A already exists with different content."
                     (definition-version-conflict-kind condition)
                     (definition-version-conflict-id condition)
                     (definition-version-conflict-version condition))))
  (:documentation "Signaled when registering different content under an existing kind/id/version."))

(define-condition definition-dependency-missing (dsl-error)
  ((kind :initarg :kind :initform nil :reader definition-dependency-missing-kind)
   (id :initarg :id :initform nil :reader definition-dependency-missing-id))
  (:report (lambda (condition stream)
             (format stream "Definition dependency ~S/~S is missing."
                     (definition-dependency-missing-kind condition)
                     (definition-dependency-missing-id condition))))
  (:documentation "Signaled when a required definition dependency is not registered."))

(define-condition definition-dependency-cycle (dsl-error)
  ((cycle :initarg :cycle :initform nil :reader definition-dependency-cycle-cycle))
  (:report (lambda (condition stream)
             (format stream "Definition dependency cycle detected: ~{~S~^ -> ~}"
                     (definition-dependency-cycle-cycle condition))))
  (:documentation "Signaled when definition dependency resolution detects a cycle."))

(define-condition definition-incompatible (dsl-error)
  ((kind :initarg :kind :initform nil :reader definition-incompatible-kind)
   (id :initarg :id :initform nil :reader definition-incompatible-id))
  (:report (lambda (condition stream)
             (format stream "Definition ~S/~S is incompatible with the requested dependency constraints."
                     (definition-incompatible-kind condition)
                     (definition-incompatible-id condition))))
  (:documentation "Signaled when a definition version constraint or dependency constraint is not satisfied."))

(define-condition definition-activation-error (dsl-error)
  ((kind :initarg :kind :initform nil :reader definition-activation-error-kind)
   (id :initarg :id :initform nil :reader definition-activation-error-id)
   (version :initarg :version :initform nil :reader definition-activation-error-version))
  (:report (lambda (condition stream)
             (format stream "Definition ~S/~S~@[ version ~A~] cannot be activated: ~A"
                     (definition-activation-error-kind condition)
                     (definition-activation-error-id condition)
                     (definition-activation-error-version condition)
                     (or (dsl-error-reason condition) "activation failed"))))
  (:documentation "Signaled when a definition activation fails closed without changing the active version."))

(define-condition definition-rollback-error (dsl-error)
  ((kind :initarg :kind :initform nil :reader definition-rollback-error-kind)
   (id :initarg :id :initform nil :reader definition-rollback-error-id)
   (version :initarg :version :initform nil :reader definition-rollback-error-version))
  (:report (lambda (condition stream)
             (format stream "Definition ~S/~S rollback to version ~A failed: ~A"
                     (definition-rollback-error-kind condition)
                     (definition-rollback-error-id condition)
                     (definition-rollback-error-version condition)
                     (or (dsl-error-reason condition) "rollback failed"))))
  (:documentation "Signaled when rolling a definition back to a target version fails closed."))
