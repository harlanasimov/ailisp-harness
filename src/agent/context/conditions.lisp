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

(define-condition invalid-context-segment (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-context-segment-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid context segment: ~A"
                     (invalid-context-segment-reason condition))))
  (:documentation "Context snapshot segment definition is invalid."))

(define-condition invalid-context-snapshot (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-context-snapshot-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid context snapshot: ~A"
                     (invalid-context-snapshot-reason condition))))
  (:documentation "Context snapshot value is invalid."))

(define-condition invalid-context-source (context-governance-error)
  ((reason :initarg :reason
           :reader invalid-context-source-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid context source: ~A"
                     (invalid-context-source-reason condition))))
  (:documentation "Context source contract or configuration is invalid."))

(define-condition context-source-failure (context-governance-error)
  ((source-name :initarg :source-name
                :initform nil
                :reader context-source-failure-source-name)
   (required-p :initarg :required-p
               :initform nil
               :reader context-source-failure-required-p)
   (cause :initarg :cause
          :initform nil
          :reader context-source-failure-cause))
  (:report (lambda (condition stream)
             (format stream "Context source ~S~:[~; (required)~] failed: ~A"
                     (context-source-failure-source-name condition)
                     (context-source-failure-required-p condition)
                     (or (context-source-failure-cause condition)
                         "source failure"))))
  (:documentation "Signaled when a required context source fails to assemble."))

(define-condition context-assembly-error (context-governance-error)
  ((reason :initarg :reason
           :reader context-assembly-error-reason))
  (:report (lambda (condition stream)
             (format stream "Context assembly failed: ~A"
                     (context-assembly-error-reason condition))))
  (:documentation "Signaled when deterministic context assembly fails."))

(define-condition context-window-exceeded (context-governance-error)
  ((estimated-tokens :initarg :estimated-tokens
                     :initform nil
                     :reader context-window-exceeded-estimated-tokens)
   (available-tokens :initarg :available-tokens
                     :initform nil
                     :reader context-window-exceeded-available-tokens))
  (:report (lambda (condition stream)
             (format stream "Context window exceeded: estimated ~A tokens, available ~A."
                     (context-window-exceeded-estimated-tokens condition)
                     (context-window-exceeded-available-tokens condition))))
  (:documentation "Signaled when a context snapshot exceeds the available input tokens."))

(define-condition context-provenance-error (context-governance-error)
  ((reason :initarg :reason
           :reader context-provenance-error-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid context provenance: ~A"
                     (context-provenance-error-reason condition))))
  (:documentation "Signaled when context provenance metadata is missing or invalid."))

(define-condition context-compaction-error (context-governance-error)
  ((reason :initarg :reason
           :reader context-compaction-error-reason))
  (:report (lambda (condition stream)
             (format stream "Context compaction failed: ~A"
                     (context-compaction-error-reason condition))))
  (:documentation "Signaled when run-level context compaction fails."))
