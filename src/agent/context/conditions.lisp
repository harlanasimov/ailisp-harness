(in-package #:ailh-context)

(define-condition context-governance-error (harness-error)
  ()
  (:documentation "Base condition for context governance errors."))

(define-condition invalid-prompt-section (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-prompt-section-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid prompt section: ~A"
                     (invalid-prompt-section-reason condition))))
  (:documentation "Prompt section definition is invalid."))

(define-condition duplicate-prompt-section (context-governance-error)
  ((name :initarg :name
         :reader duplicate-prompt-section-name))
  (:report (lambda (condition stream)
             (format stream "A prompt section named ~S is already registered."
                     (duplicate-prompt-section-name condition))))
  (:documentation "Prompt section name is already registered in the registry."))

(define-condition unknown-prompt-section (context-governance-error)
  ((name :initarg :name
         :reader unknown-prompt-section-name))
  (:report (lambda (condition stream)
             (format stream "No prompt section named ~S is registered."
                     (unknown-prompt-section-name condition))))
  (:documentation "Referenced prompt section is not registered."))

(define-condition invalid-prompt-registry (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-prompt-registry-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid prompt registry: ~A"
                     (invalid-prompt-registry-reason condition))))
  (:documentation "Prompt registry configuration or operation is invalid."))

(define-condition invalid-context-budget (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-context-budget-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid context budget: ~A"
                     (invalid-context-budget-reason condition))))
  (:documentation "Context token budget configuration is invalid."))

(define-condition invalid-token-meter (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-token-meter-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid token meter: ~A"
                     (invalid-token-meter-reason condition))))
  (:documentation "Token meter configuration or measurement is invalid."))

(define-condition invalid-workspace-instructions (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-workspace-instructions-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workspace instructions: ~A"
                     (invalid-workspace-instructions-reason condition))))
  (:documentation "Workspace instruction loading or configuration is invalid."))

(define-condition invalid-compaction (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-compaction-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid compaction: ~A"
                     (invalid-compaction-reason condition))))
  (:documentation "Context compaction request or configuration is invalid."))

(define-condition invalid-content-store (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-content-store-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid content store: ~A"
                     (invalid-content-store-reason condition))))
  (:documentation "Content store configuration or operation is invalid."))

(define-condition invalid-artifact (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-artifact-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid artifact: ~A"
                     (invalid-artifact-reason condition))))
  (:documentation "Artifact metadata, content, or identifier is invalid."))

(define-condition artifact-not-found (context-governance-error)
  ((locator :initarg :locator
            :reader artifact-not-found-locator))
  (:report (lambda (condition stream)
             (format stream "No artifact found for locator ~S."
                     (artifact-not-found-locator condition))))
  (:documentation "Requested stored artifact is not present in the content store."))
