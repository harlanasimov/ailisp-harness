(in-package #:ailh-task)

(define-condition task-domain-error (harness-error)
  ((reason :initarg :reason
           :reader task-domain-error-reason))
  (:report (lambda (condition stream)
             (format stream "Task domain error: ~A"
                     (task-domain-error-reason condition))))
  (:documentation "Base condition for RFC-0010 Task domain errors."))

(define-condition task-error (task-domain-error)
  ()
  (:documentation "Compatibility base condition for Task domain errors."))

(define-condition invalid-task (task-domain-error)
  ((reason :initarg :reason :reader invalid-task-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid task: ~A" (invalid-task-reason condition))))
  (:documentation "Signaled when a Task entity or specification is malformed."))

(define-condition unknown-task (task-domain-error)
  ((task-id :initarg :task-id :reader unknown-task-task-id))
  (:report (lambda (condition stream)
             (format stream "Unknown task ~S." (unknown-task-task-id condition))))
  (:documentation "Signaled when a Task id is not present in the task store."))

(define-condition duplicate-task (task-domain-error)
  ((task-id :initarg :task-id :reader duplicate-task-task-id))
  (:report (lambda (condition stream)
             (format stream "Task ~S already exists."
                     (duplicate-task-task-id condition))))
  (:documentation "Signaled when creating a Task with an existing id."))

(define-condition task-version-conflict (task-domain-error)
  ((task-id :initarg :task-id :reader task-version-conflict-task-id)
   (expected-version :initarg :expected-version
                     :reader task-version-conflict-expected-version)
   (actual-version :initarg :actual-version
                   :reader task-version-conflict-actual-version))
  (:report (lambda (condition stream)
             (format stream "Task ~S version conflict: expected ~S, actual ~S."
                     (task-version-conflict-task-id condition)
                     (task-version-conflict-expected-version condition)
                     (task-version-conflict-actual-version condition))))
  (:documentation "Signaled when optimistic concurrency check fails."))

(define-condition invalid-task-transition (task-domain-error)
  ((task-id :initarg :task-id :reader invalid-task-transition-task-id)
   (from :initarg :from :reader invalid-task-transition-from)
   (to :initarg :to :reader invalid-task-transition-to)
   (reason :initarg :reason :initform nil :reader invalid-task-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid task transition for ~S: ~S -> ~S~@[ (~A)~]."
                     (invalid-task-transition-task-id condition)
                     (invalid-task-transition-from condition)
                     (invalid-task-transition-to condition)
                     (invalid-task-transition-reason condition))))
  (:documentation "Signaled when a Task lifecycle transition is not allowed."))

(define-condition task-dependency-cycle (task-domain-error)
  ((task-id :initarg :task-id :reader task-dependency-cycle-task-id)
   (task-ids :initarg :task-ids :initform nil :reader task-dependency-cycle-task-ids))
  (:report (lambda (condition stream)
             (format stream "Task dependency cycle involving ~S: ~S."
                     (task-dependency-cycle-task-id condition)
                     (task-dependency-cycle-task-ids condition))))
  (:documentation "Signaled when Task dependencies form a cycle."))

(define-condition task-dependency-error (task-domain-error)
  ((task-id :initarg :task-id :reader task-dependency-error-task-id)
   (dependency-id :initarg :dependency-id
                  :reader task-dependency-error-dependency-id)
   (reason :initarg :reason :reader task-dependency-error-reason))
  (:report (lambda (condition stream)
             (format stream "Task dependency error for ~S -> ~S: ~A"
                     (task-dependency-error-task-id condition)
                     (task-dependency-error-dependency-id condition)
                     (task-dependency-error-reason condition))))
  (:documentation "Signaled when a Task dependency reference is invalid."))

(define-condition task-completion-criteria-failed (task-domain-error)
  ((task-id :initarg :task-id
            :reader task-completion-criteria-failed-task-id)
   (criteria :initarg :criteria :initform nil
             :reader task-completion-criteria-failed-criteria))
  (:report (lambda (condition stream)
             (format stream "Task ~S completion criteria not satisfied: ~S."
                     (task-completion-criteria-failed-task-id condition)
                     (task-completion-criteria-failed-criteria condition))))
  (:documentation "Signaled when completion is attempted before criteria pass."))

(define-condition task-retry-not-allowed (task-domain-error)
  ((task-id :initarg :task-id :reader task-retry-not-allowed-task-id)
   (reason :initarg :reason :initform nil :reader task-retry-not-allowed-reason))
  (:report (lambda (condition stream)
             (format stream "Task ~S cannot be reopened by retry policy: ~A."
                     (task-retry-not-allowed-task-id condition)
                     (task-retry-not-allowed-reason condition))))
  (:documentation "Signaled when a failed/cancelled Task has no retry policy."))

(define-condition task-access-denied (task-domain-error)
  ((task-id :initarg :task-id :reader task-access-denied-task-id)
   (action :initarg :action :reader task-access-denied-action)
   (reason :initarg :reason :reader task-access-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Task ~S access denied for ~S: ~A"
                     (task-access-denied-task-id condition)
                     (task-access-denied-action condition)
                     (task-access-denied-reason condition))))
  (:documentation "Signaled when authorization or ownership policy denies a Task operation."))
