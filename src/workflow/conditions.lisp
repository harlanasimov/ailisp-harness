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

;;; RFC-0021 Phase 2 planning, durable execution, approval, and recovery conditions

(define-condition workflow-definition-invalid (invalid-workflow)
  ()
  (:documentation "Signaled when an RFC-0021 workflow definition is invalid."))

(define-condition workflow-plan-invalid (workflow-error)
  ((plan-id :initarg :plan-id :initform nil :reader workflow-plan-invalid-plan-id)
   (reason :initarg :reason :reader workflow-plan-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow plan~@[ ~S~]: ~A"
                     (workflow-plan-invalid-plan-id condition)
                     (workflow-plan-invalid-reason condition))))
  (:documentation "Signaled when a plan fails schema, dependency, or risk validation."))

(define-condition workflow-dependency-cycle (workflow-activity-cycle)
  ()
  (:documentation "Signaled when a plan or workflow dependency graph contains a cycle."))

(define-condition workflow-state-conflict (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil :reader workflow-state-conflict-workflow-id)
   (expected-version :initarg :expected-version :initform nil
                     :reader workflow-state-conflict-expected-version)
   (actual-version :initarg :actual-version :initform nil
                   :reader workflow-state-conflict-actual-version)
   (from :initarg :from :initform nil :reader workflow-state-conflict-from)
   (to :initarg :to :initform nil :reader workflow-state-conflict-to)
   (reason :initarg :reason :initform nil :reader workflow-state-conflict-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow state conflict for ~S: ~S -> ~S (expected version ~S, actual ~S)~@[ (~A)~]."
                     (workflow-state-conflict-workflow-id condition)
                     (workflow-state-conflict-from condition)
                     (workflow-state-conflict-to condition)
                     (workflow-state-conflict-expected-version condition)
                     (workflow-state-conflict-actual-version condition)
                     (workflow-state-conflict-reason condition))))
  (:documentation "Signaled when a workflow or step transition violates state/version constraints."))

(define-condition workflow-step-failed (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil :reader workflow-step-failed-workflow-id)
   (step-id :initarg :step-id :initform nil :reader workflow-step-failed-step-id)
   (reason :initarg :reason :initform nil :reader workflow-step-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S step ~S failed: ~A"
                     (workflow-step-failed-workflow-id condition)
                     (workflow-step-failed-step-id condition)
                     (workflow-step-failed-reason condition))))
  (:documentation "Signaled or recorded when a workflow step fails."))

(define-condition workflow-deadline-exceeded (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil :reader workflow-deadline-exceeded-workflow-id)
   (deadline :initarg :deadline :initform nil :reader workflow-deadline-exceeded-deadline)
   (now :initarg :now :initform nil :reader workflow-deadline-exceeded-now)
   (reason :initarg :reason :initform nil :reader workflow-deadline-exceeded-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S deadline exceeded at ~S (deadline ~S)~@[ (~A)~]."
                     (workflow-deadline-exceeded-workflow-id condition)
                     (workflow-deadline-exceeded-now condition)
                     (workflow-deadline-exceeded-deadline condition)
                     (workflow-deadline-exceeded-reason condition))))
  (:documentation "Signaled when a workflow or step deadline is exceeded."))

(define-condition workflow-budget-exceeded (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil :reader workflow-budget-exceeded-workflow-id)
   (reason :initarg :reason :initform nil :reader workflow-budget-exceeded-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S budget exceeded: ~A"
                     (workflow-budget-exceeded-workflow-id condition)
                     (workflow-budget-exceeded-reason condition))))
  (:documentation "Signaled when a workflow budget cannot admit further execution."))

(define-condition workflow-activity-indeterminate (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil
                :reader workflow-activity-indeterminate-workflow-id)
   (activity-id :initarg :activity-id :initform nil
                :reader workflow-activity-indeterminate-activity-id)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader workflow-activity-indeterminate-idempotency-key)
   (reason :initarg :reason :initform nil
           :reader workflow-activity-indeterminate-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S activity ~S is indeterminate~@[ (~A)~]: ~A"
                     (workflow-activity-indeterminate-workflow-id condition)
                     (workflow-activity-indeterminate-activity-id condition)
                     (workflow-activity-indeterminate-idempotency-key condition)
                     (workflow-activity-indeterminate-reason condition))))
  (:documentation "Signaled when an external side effect may have occurred but its outcome is unknown."))

(define-condition workflow-lease-lost (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil :reader workflow-lease-lost-workflow-id)
   (step-id :initarg :step-id :initform nil :reader workflow-lease-lost-step-id)
   (owner :initarg :owner :initform nil :reader workflow-lease-lost-owner)
   (reason :initarg :reason :initform nil :reader workflow-lease-lost-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S step ~S lease lost for owner ~S: ~A"
                     (workflow-lease-lost-workflow-id condition)
                     (workflow-lease-lost-step-id condition)
                     (workflow-lease-lost-owner condition)
                     (workflow-lease-lost-reason condition))))
  (:documentation "Signaled when a step lease is stale, expired, or superseded by a fencing token."))

(define-condition workflow-recovery-failed (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil :reader workflow-recovery-failed-workflow-id)
   (reason :initarg :reason :initform nil :reader workflow-recovery-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S recovery failed: ~A"
                     (workflow-recovery-failed-workflow-id condition)
                     (workflow-recovery-failed-reason condition))))
  (:documentation "Signaled when workflow recovery cannot safely continue."))

(define-condition workflow-compensation-failed (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil
                :reader workflow-compensation-failed-workflow-id)
   (activity-id :initarg :activity-id :initform nil
                :reader workflow-compensation-failed-activity-id)
   (reason :initarg :reason :initform nil
           :reader workflow-compensation-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S compensation for ~S failed: ~A"
                     (workflow-compensation-failed-workflow-id condition)
                     (workflow-compensation-failed-activity-id condition)
                     (workflow-compensation-failed-reason condition))))
  (:documentation "Signaled or recorded when compensation cannot complete automatically."))

(define-condition workflow-approval-expired (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil
                :reader workflow-approval-expired-workflow-id)
   (approval-id :initarg :approval-id :initform nil
                :reader workflow-approval-expired-approval-id)
   (expires-at :initarg :expires-at :initform nil
               :reader workflow-approval-expired-expires-at)
   (reason :initarg :reason :initform nil
           :reader workflow-approval-expired-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S approval ~S expired at ~S: ~A"
                     (workflow-approval-expired-workflow-id condition)
                     (workflow-approval-expired-approval-id condition)
                     (workflow-approval-expired-expires-at condition)
                     (workflow-approval-expired-reason condition))))
  (:documentation "Signaled when an approval request expires before a decision."))

(define-condition workflow-signal-invalid (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil
                :reader workflow-signal-invalid-workflow-id)
   (signal-id :initarg :signal-id :initform nil
              :reader workflow-signal-invalid-signal-id)
   (reason :initarg :reason :initform nil
           :reader workflow-signal-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S signal ~S is invalid: ~A"
                     (workflow-signal-invalid-workflow-id condition)
                     (workflow-signal-invalid-signal-id condition)
                     (workflow-signal-invalid-reason condition))))
  (:documentation "Signaled when a workflow signal fails validation, ownership, or idempotency checks."))

(define-condition workflow-security-denied (workflow-error)
  ((workflow-id :initarg :workflow-id :initform nil
                :reader workflow-security-denied-workflow-id)
   (step-id :initarg :step-id :initform nil
            :reader workflow-security-denied-step-id)
   (reason :initarg :reason :initform nil
           :reader workflow-security-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Workflow ~S step ~S denied by security policy: ~A"
                     (workflow-security-denied-workflow-id condition)
                     (workflow-security-denied-step-id condition)
                     (workflow-security-denied-reason condition))))
  (:documentation "Signaled when workflow authorization or governance fails closed."))
