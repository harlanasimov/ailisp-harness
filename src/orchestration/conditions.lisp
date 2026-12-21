(in-package #:lisp-harness.orchestration)

(define-condition orchestration-error (harness-error)
  ()
  (:documentation "Base condition for skill, workflow, and subagent orchestration errors."))

;;; Skill conditions

(define-condition skill-error (orchestration-error)
  ()
  (:documentation "Base condition for skill model and registry errors."))

(define-condition invalid-skill (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill: ~A"
                     (invalid-skill-reason condition))))
  (:documentation "Signaled when a skill definition is malformed."))

(define-condition duplicate-skill (skill-error)
  ((skill-id :initarg :skill-id
             :reader duplicate-skill-id))
  (:report (lambda (condition stream)
             (format stream "A skill with id ~S is already registered."
                     (duplicate-skill-id condition))))
  (:documentation "Signaled when registering a skill id that already exists."))

(define-condition unknown-skill (skill-error)
  ((skill-id :initarg :skill-id
             :reader unknown-skill-id))
  (:report (lambda (condition stream)
             (format stream "No skill with id ~S is registered."
                     (unknown-skill-id condition))))
  (:documentation "Signaled when resolving a skill id that is not registered."))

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

;;; Workflow conditions

(define-condition workflow-error (orchestration-error)
  ()
  (:documentation "Base condition for workflow definition and execution errors."))

(define-condition invalid-workflow (workflow-error)
  ((reason :initarg :reason
           :reader invalid-workflow-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow: ~A"
                     (invalid-workflow-reason condition))))
  (:documentation "Signaled when a workflow definition is malformed."))

(define-condition invalid-workflow-step (workflow-error)
  ((reason :initarg :reason
           :reader invalid-workflow-step-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow step: ~A"
                     (invalid-workflow-step-reason condition))))
  (:documentation "Signaled when a workflow step definition is malformed."))

(define-condition duplicate-workflow (workflow-error)
  ((workflow-id :initarg :workflow-id
                :reader duplicate-workflow-id))
  (:report (lambda (condition stream)
             (format stream "A workflow with id ~S is already registered."
                     (duplicate-workflow-id condition))))
  (:documentation "Signaled when registering a workflow id that already exists."))

(define-condition duplicate-workflow-step (workflow-error)
  ((step-id :initarg :step-id
            :reader duplicate-workflow-step-id))
  (:report (lambda (condition stream)
             (format stream "A workflow step with id ~S is duplicated."
                     (duplicate-workflow-step-id condition))))
  (:documentation "Signaled when a workflow contains duplicate step ids."))

(define-condition invalid-workflow-template (workflow-error)
  ((reason :initarg :reason
           :reader invalid-workflow-template-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow prompt template: ~A"
                     (invalid-workflow-template-reason condition))))
  (:documentation "Signaled when workflow prompt rendering fails."))

(define-condition invalid-workflow-execution (workflow-error)
  ((reason :initarg :reason
           :reader invalid-workflow-execution-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow execution: ~A"
                     (invalid-workflow-execution-reason condition))))
  (:documentation "Signaled when workflow execution arguments or factory results are invalid."))

;;; Subagent conditions

(define-condition subagent-error (orchestration-error)
  ()
  (:documentation "Base condition for subagent configuration and execution errors."))

(define-condition invalid-subagent (subagent-error)
  ((reason :initarg :reason
           :reader invalid-subagent-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid subagent: ~A"
                     (invalid-subagent-reason condition))))
  (:documentation "Signaled when a subagent specification is malformed."))

(define-condition invalid-subagent-execution (subagent-error)
  ((reason :initarg :reason
           :reader invalid-subagent-execution-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid subagent execution: ~A"
                     (invalid-subagent-execution-reason condition))))
  (:documentation "Signaled when subagent execution inputs or isolation setup are invalid."))

(define-condition subagent-budget-exceeded (subagent-error)
  ((kind :initarg :kind
         :reader subagent-budget-exceeded-kind)
   (limit :initarg :limit
          :reader subagent-budget-exceeded-limit)
   (used :initarg :used
          :reader subagent-budget-exceeded-used)
   (tool-id :initarg :tool-id
            :initform nil
            :reader subagent-budget-exceeded-tool-id))
  (:report (lambda (condition stream)
             (format stream "Subagent ~A budget exceeded (limit ~D, used ~D)~@[ for tool ~S~]."
                     (subagent-budget-exceeded-kind condition)
                     (subagent-budget-exceeded-limit condition)
                     (subagent-budget-exceeded-used condition)
                     (subagent-budget-exceeded-tool-id condition))))
  (:documentation "Signaled when a subagent exceeds an enforced resource budget."))
