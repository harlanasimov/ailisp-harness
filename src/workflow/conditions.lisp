(in-package #:ailh-workflow)

;;; Workflow definition and execution conditions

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


(define-condition workflow-approval-denied (workflow-error)
  ((step-id :initarg :step-id
            :reader workflow-approval-denied-step-id)
   (reason :initarg :reason
           :reader workflow-approval-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow step ~S approval denied: ~A"
                     (workflow-approval-denied-step-id condition)
                     (workflow-approval-denied-reason condition))))
  (:documentation "Signaled/returned when a workflow approval boundary denies a step."))

(define-condition workflow-cancelled (workflow-error)
  ((reason :initarg :reason
           :reader workflow-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow cancelled: ~A"
                     (workflow-cancelled-reason condition))))
  (:documentation "Recorded when a workflow run stops because of cancellation."))


(define-condition workflow-version-error (workflow-error)
  ()
  (:documentation "Base condition for versioned workflow graph errors."))

(define-condition invalid-workflow-activity (workflow-version-error)
  ((reason :initarg :reason :reader invalid-workflow-activity-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow activity: ~A"
                     (invalid-workflow-activity-reason condition))))
  (:documentation "Signaled when a workflow activity definition is malformed."))

(define-condition duplicate-workflow-version (workflow-version-error)
  ((workflow-id :initarg :workflow-id :reader duplicate-workflow-version-workflow-id)
   (version :initarg :version :reader duplicate-workflow-version-version))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S version ~A is already registered with different content."
                     (duplicate-workflow-version-workflow-id condition)
                     (duplicate-workflow-version-version condition))))
  (:documentation "Signaled when registering a conflicting workflow version."))

(define-condition workflow-version-mismatch (workflow-version-error)
  ((expected :initarg :expected :reader workflow-version-mismatch-expected)
   (actual :initarg :actual :reader workflow-version-mismatch-actual))
  (:report (lambda (condition stream)
             (format stream "Workflow definition mismatch: expected ~S, got ~S."
                     (workflow-version-mismatch-expected condition)
                     (workflow-version-mismatch-actual condition))))
  (:documentation "Signaled when resuming a run with a different workflow definition version/hash."))

(define-condition workflow-activity-cycle (workflow-version-error)
  ((workflow-id :initarg :workflow-id :reader workflow-activity-cycle-workflow-id)
   (activity-id :initarg :activity-id :reader workflow-activity-cycle-activity-id)
   (activity-ids :initarg :activity-ids :reader workflow-activity-cycle-activity-ids))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S activity dependency cycle at ~S: ~S."
                     (workflow-activity-cycle-workflow-id condition)
                     (workflow-activity-cycle-activity-id condition)
                     (workflow-activity-cycle-activity-ids condition))))
  (:documentation "Signaled when workflow activity dependencies contain a cycle."))


(define-condition invalid-orchestration-target (orchestration-error)
  ((reason :initarg :reason
           :reader invalid-orchestration-target-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow event target: ~A"
                     (invalid-orchestration-target-reason condition))))
  (:documentation "Signaled when a workflow helper receives an invalid event target."))
