(in-package #:lisp-harness.execution-protocol)

(define-condition execution-protocol-error (harness-error)
  ((reason :initarg :reason
           :reader execution-protocol-error-reason))
  (:report (lambda (condition stream)
             (format stream "Execution protocol error: ~A"
                     (execution-protocol-error-reason condition))))
  (:documentation "Base condition for execution backend protocol errors."))

(define-condition invalid-execution-request (execution-protocol-error)
  ((reason :initarg :reason
           :reader invalid-execution-request-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid execution request: ~A"
                     (invalid-execution-request-reason condition))))
  (:documentation "Signaled when an <EXECUTION-REQUEST> is malformed."))

(define-condition invalid-execution-profile (execution-protocol-error)
  ((reason :initarg :reason
           :reader invalid-execution-profile-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid execution profile: ~A"
                     (invalid-execution-profile-reason condition))))
  (:documentation "Signaled when an <EXECUTION-PROFILE> is malformed."))

(define-condition invalid-execution-backend (execution-protocol-error)
  ((reason :initarg :reason
           :reader invalid-execution-backend-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid execution backend: ~A"
                     (invalid-execution-backend-reason condition))))
  (:documentation "Signaled when an <EXECUTION-BACKEND> or registration is malformed."))

(define-condition execution-backend-unavailable (execution-protocol-error)
  ((backend-id :initarg :backend-id
               :initform nil
               :reader execution-backend-unavailable-backend-id)
   (reason :initarg :reason
           :reader execution-backend-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Execution backend ~S unavailable: ~A"
                     (execution-backend-unavailable-backend-id condition)
                     (execution-backend-unavailable-reason condition))))
  (:documentation "Signaled when a backend cannot serve an execution request."))

(define-condition unsupported-execution-operation (execution-protocol-error)
  ((operation :initarg :operation
              :reader unsupported-execution-operation-operation)
   (backend-id :initarg :backend-id
               :initform nil
               :reader unsupported-execution-operation-backend-id)
   (reason :initarg :reason
           :initform "Operation is not supported."
           :reader execution-protocol-error-reason))
  (:report (lambda (condition stream)
             (format stream "Execution backend ~S does not support operation ~S: ~A"
                     (unsupported-execution-operation-backend-id condition)
                     (unsupported-execution-operation-operation condition)
                     (execution-protocol-error-reason condition))))
  (:documentation "Signaled when a backend, service, or lifecycle hook does not support an operation."))

(define-condition execution-security-denied (execution-protocol-error)
  ((decision :initarg :decision
             :initform nil
             :reader execution-security-denied-decision)
   (reason :initarg :reason
           :reader execution-security-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Execution denied by security policy: ~A"
                     (execution-security-denied-reason condition))))
  (:documentation "Signaled when an execution request lacks a valid allow decision or policy denies it."))

(define-condition execution-profile-denied (execution-protocol-error)
  ((profile-id :initarg :profile-id
               :initform nil
               :reader execution-profile-denied-profile-id)
   (operation :initarg :operation
              :reader execution-profile-denied-operation)
   (reason :initarg :reason
           :reader execution-profile-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Execution profile ~S denied operation ~S: ~A"
                     (execution-profile-denied-profile-id condition)
                     (execution-profile-denied-operation condition)
                     (execution-profile-denied-reason condition))))
  (:documentation "Signaled when an execution profile does not allow the requested operation."))

(define-condition execution-budget-exceeded (execution-protocol-error)
  ((backend-id :initarg :backend-id
               :initform nil
               :reader execution-budget-exceeded-backend-id)
   (resource :initarg :resource
             :reader execution-budget-exceeded-resource)
   (limit :initarg :limit
          :reader execution-budget-exceeded-limit)
   (used :initarg :used
         :initform 0
         :reader execution-budget-exceeded-used)
   (requested :initarg :requested
              :initform 0
              :reader execution-budget-exceeded-requested)
   (reason :initarg :reason
           :initform "Backend execution budget exceeded."
           :reader execution-budget-exceeded-reason))
  (:report (lambda (condition stream)
             (format stream "Execution backend ~S exceeded ~S budget: used ~A + requested ~A > limit ~A (~A)"
                     (execution-budget-exceeded-backend-id condition)
                     (execution-budget-exceeded-resource condition)
                     (execution-budget-exceeded-used condition)
                     (execution-budget-exceeded-requested condition)
                     (execution-budget-exceeded-limit condition)
                     (execution-budget-exceeded-reason condition))))
  (:documentation "Signaled when a backend-level execution usage budget would be exceeded."))

(define-condition invalid-execution-usage (execution-protocol-error)
  ((reason :initarg :reason
           :reader invalid-execution-usage-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid execution usage: ~A"
                     (invalid-execution-usage-reason condition))))
  (:documentation "Signaled when execution resource usage data is malformed."))

(define-condition resource-limit-exceeded (execution-protocol-error)
  ((backend-id :initarg :backend-id
               :initform nil
               :reader resource-limit-exceeded-backend-id)
   (resource :initarg :resource
             :reader resource-limit-exceeded-resource)
   (limit :initarg :limit
          :reader resource-limit-exceeded-limit)
   (used :initarg :used
         :initform nil
         :reader resource-limit-exceeded-used)
   (reason :initarg :reason
           :initform "Execution resource limit exceeded."
           :reader resource-limit-exceeded-reason))
  (:report (lambda (condition stream)
             (format stream "Execution backend ~S resource ~S limit exceeded: used ~A > limit ~A (~A)"
                     (resource-limit-exceeded-backend-id condition)
                     (resource-limit-exceeded-resource condition)
                     (resource-limit-exceeded-used condition)
                     (resource-limit-exceeded-limit condition)
                     (resource-limit-exceeded-reason condition))))
  (:documentation "Signaled when an execution result exceeds request or profile resource limits."))

(define-condition execution-isolation-unsupported (execution-protocol-error)
  ((backend-id :initarg :backend-id
               :initform nil
               :reader execution-isolation-unsupported-backend-id)
   (required-level :initarg :required-level
                   :initform nil
                   :reader execution-isolation-unsupported-required-level)
   (backend-level :initarg :backend-level
                  :initform nil
                  :reader execution-isolation-unsupported-backend-level)
   (reason :initarg :reason
           :initform "Backend cannot satisfy required isolation level."
           :reader execution-isolation-unsupported-reason))
  (:report (lambda (condition stream)
             (format stream "Execution backend ~S declares isolation ~S but profile requires ~S: ~A"
                     (execution-isolation-unsupported-backend-id condition)
                     (execution-isolation-unsupported-backend-level condition)
                     (execution-isolation-unsupported-required-level condition)
                     (execution-isolation-unsupported-reason condition))))
  (:documentation "Signaled when a backend cannot provide the requested isolation level."))

(define-condition execution-quota-unsupported (execution-protocol-error)
  ((backend-id :initarg :backend-id
               :initform nil
               :reader execution-quota-unsupported-backend-id)
   (resources :initarg :resources
              :initform nil
              :reader execution-quota-unsupported-resources)
   (reason :initarg :reason
           :initform "Backend cannot enforce requested resource quotas."
           :reader execution-quota-unsupported-reason))
  (:report (lambda (condition stream)
             (format stream "Execution backend ~S cannot enforce resource quotas ~S: ~A"
                     (execution-quota-unsupported-backend-id condition)
                     (execution-quota-unsupported-resources condition)
                     (execution-quota-unsupported-reason condition))))
  (:documentation "Signaled when backend-native quota enforcement is required but unsupported."))

(define-condition invalid-container-profile (execution-protocol-error)
  ((reason :initarg :reason
           :reader invalid-container-profile-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid container profile: ~A"
                     (invalid-container-profile-reason condition))))
  (:documentation "Signaled when a container profile or runtime specification is malformed."))

(define-condition container-security-violation (execution-protocol-error)
  ((profile-id :initarg :profile-id
               :initform nil
               :reader container-security-violation-profile-id)
   (reason :initarg :reason
           :reader container-security-violation-reason))
  (:report (lambda (condition stream)
             (format stream "Container profile ~S violates container security policy: ~A"
                     (container-security-violation-profile-id condition)
                     (container-security-violation-reason condition))))
  (:documentation "Signaled when container settings violate mandatory isolation rules."))

(define-condition container-runtime-error (execution-protocol-error)
  ((runtime :initarg :runtime
            :initform nil
            :reader container-runtime-error-runtime)
   (reason :initarg :reason
           :reader container-runtime-error-reason))
  (:report (lambda (condition stream)
             (format stream "Container runtime ~S failed: ~A"
                     (container-runtime-error-runtime condition)
                     (container-runtime-error-reason condition))))
  (:documentation "Signaled when a container driver operation fails."))

(define-condition invalid-remote-worker (execution-protocol-error)
  ((reason :initarg :reason
           :reader invalid-remote-worker-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid remote worker: ~A"
                     (invalid-remote-worker-reason condition))))
  (:documentation "Signaled when a remote worker or registry entry is malformed."))

(define-condition remote-worker-untrusted (execution-protocol-error)
  ((worker-id :initarg :worker-id
              :initform nil
              :reader remote-worker-untrusted-worker-id)
   (reason :initarg :reason
           :reader remote-worker-untrusted-reason))
  (:report (lambda (condition stream)
             (format stream "Remote worker ~S is not trusted: ~A"
                     (remote-worker-untrusted-worker-id condition)
                     (remote-worker-untrusted-reason condition))))
  (:documentation "Signaled when a worker lacks authenticated identity/certificate trust."))

(define-condition remote-worker-unavailable (execution-protocol-error)
  ((worker-id :initarg :worker-id
              :initform nil
              :reader remote-worker-unavailable-worker-id)
   (reason :initarg :reason
           :reader remote-worker-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Remote worker ~S unavailable: ~A"
                     (remote-worker-unavailable-worker-id condition)
                     (remote-worker-unavailable-reason condition))))
  (:documentation "Signaled when no healthy, capable remote worker can serve a request."))

(define-condition remote-protocol-error (execution-protocol-error)
  ((worker-id :initarg :worker-id
              :initform nil
              :reader remote-protocol-error-worker-id)
   (execution-id :initarg :execution-id
                 :initform nil
                 :reader remote-protocol-error-execution-id)
   (reason :initarg :reason
           :reader remote-protocol-error-reason))
  (:report (lambda (condition stream)
             (format stream "Remote execution protocol error (worker ~S, execution ~S): ~A"
                     (remote-protocol-error-worker-id condition)
                     (remote-protocol-error-execution-id condition)
                     (remote-protocol-error-reason condition))))
  (:documentation "Signaled on malformed, replayed, or inconsistent remote worker messages/results."))
