(in-package #:ailh-agent-protocol)

(define-condition agent-runtime-error (harness-error)
  ((reason :initarg :reason
           :initform nil
           :reader agent-runtime-error-reason))
  (:report (lambda (condition stream)
             (format stream "Agent runtime protocol error: ~A"
                     (or (agent-runtime-error-reason condition)
                         "unspecified protocol violation"))))
  (:documentation "Base condition for agent runtime protocol violations."))

(define-condition invalid-agent-runtime-transition (agent-runtime-error)
  ((from :initarg :from
         :initform nil
         :reader invalid-agent-runtime-transition-from)
   (to :initarg :to
       :reader invalid-agent-runtime-transition-to)
   (reason :initarg :reason
           :initform nil
           :reader invalid-agent-runtime-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent runtime transition ~S -> ~S: ~A"
                     (invalid-agent-runtime-transition-from condition)
                     (invalid-agent-runtime-transition-to condition)
                     (or (invalid-agent-runtime-transition-reason condition)
                         "transition is not allowed"))))
  (:documentation "Signaled when a run state transition or phase is invalid."))

(defun %invalid-runtime (control &rest arguments)
  (error 'agent-runtime-error
         :reason (apply #'format nil control arguments)))

;;; RFC-0007 Run lifecycle conditions

(define-condition run-error (agent-runtime-error)
  ((run-id :initarg :run-id
           :initform nil
           :reader run-error-run-id))
  (:report (lambda (condition stream)
             (format stream "Run ~A error: ~A"
                     (or (run-error-run-id condition) "<unknown>")
                     (or (agent-runtime-error-reason condition)
                         "run operation failed"))))
  (:documentation "Base condition for RFC-0007 Run lifecycle failures."))

(defun run-error-reason (condition)
  "Return CONDITION's human-readable Run error reason."
  (agent-runtime-error-reason condition))

(define-condition invalid-run-transition (run-error)
  ((from :initarg :from
         :initform nil
         :reader invalid-run-transition-from)
   (to :initarg :to
       :initform nil
       :reader invalid-run-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid Run ~A transition ~S -> ~S: ~A"
                     (or (run-error-run-id condition) "<unknown>")
                     (invalid-run-transition-from condition)
                     (invalid-run-transition-to condition)
                     (or (run-error-reason condition)
                         "transition is not allowed"))))
  (:documentation "Signaled when a Run transition violates the canonical state machine."))

(defun invalid-run-transition-run-id (condition)
  "Return the Run identity carried by CONDITION."
  (run-error-run-id condition))

(defun invalid-run-transition-reason (condition)
  "Return the reason carried by CONDITION."
  (run-error-reason condition))

(define-condition run-not-found (run-error)
  ()
  (:report (lambda (condition stream)
             (format stream "Run ~A was not found: ~A"
                     (or (run-error-run-id condition) "<unknown>")
                     (or (run-error-reason condition) "unknown run"))))
  (:documentation "Signaled when a Run identity is not registered with a Run Manager."))

(define-condition run-limit-exceeded (run-error)
  ((limit :initarg :limit
          :initform nil
          :reader run-limit-exceeded-limit)
   (used :initarg :used
         :initform nil
         :reader run-limit-exceeded-used)
   (requested :initarg :requested
              :initform nil
              :reader run-limit-exceeded-requested))
  (:report (lambda (condition stream)
             (format stream "Run ~A exceeded ~S limit (used ~A, requested ~A): ~A"
                     (or (run-error-run-id condition) "<unknown>")
                     (run-limit-exceeded-limit condition)
                     (run-limit-exceeded-used condition)
                     (run-limit-exceeded-requested condition)
                     (or (run-error-reason condition) "limit exceeded"))))
  (:documentation "Signaled when a Run exceeds a configured execution limit."))

(define-condition run-cancelled (run-error)
  ()
  (:report (lambda (condition stream)
             (format stream "Run ~A was cancelled: ~A"
                     (or (run-error-run-id condition) "<unknown>")
                     (or (run-error-reason condition) "cancelled"))))
  (:documentation "Signaled when work for a Run observes cancellation."))

(define-condition run-timed-out (run-error)
  ((deadline :initarg :deadline
             :initform nil
             :reader run-timed-out-deadline))
  (:report (lambda (condition stream)
             (format stream "Run ~A timed out~@[ (deadline ~A)~]: ~A"
                     (or (run-error-run-id condition) "<unknown>")
                     (run-timed-out-deadline condition)
                     (or (run-error-reason condition) "deadline exceeded"))))
  (:documentation "Signaled when a Run exceeds its execution deadline."))

(define-condition run-already-finalized (run-error)
  ((existing-outcome :initarg :existing-outcome
                     :initform nil
                     :reader run-already-finalized-existing-outcome)
   (requested-outcome :initarg :requested-outcome
                      :initform nil
                      :reader run-already-finalized-requested-outcome))
  (:report (lambda (condition stream)
             (format stream "Run ~A is already finalized as ~S; cannot finalize as ~S."
                     (or (run-error-run-id condition) "<unknown>")
                     (run-already-finalized-existing-outcome condition)
                     (run-already-finalized-requested-outcome condition))))
  (:documentation "Signaled when duplicate finalization uses a mismatched outcome."))

(define-condition run-manager-unavailable (run-error)
  ()
  (:report (lambda (condition stream)
             (format stream "Run Manager is unavailable~@[ for Run ~A~]: ~A"
                     (run-error-run-id condition)
                     (or (run-error-reason condition) "service unavailable"))))
  (:documentation "Signaled when a required Run Manager service or collaborator is unavailable."))

(define-condition run-loop-error (run-error)
  ((cause :initarg :cause
          :initform nil
          :reader run-loop-error-cause))
  (:report (lambda (condition stream)
             (format stream "Run ~A Agent Loop failed: ~A~@[ (~A)~]"
                     (or (run-error-run-id condition) "<unknown>")
                     (or (run-error-reason condition) "loop failure")
                     (run-loop-error-cause condition))))
  (:documentation "Signaled when the Agent Loop implementation fails for a Run."))

;;; RFC-0009 Context and Handoff conditions

(define-condition context-controller-error (agent-runtime-error)
  ((controller :initarg :controller
               :initform nil
               :reader context-controller-error-controller)
   (run-id :initarg :run-id
           :initform nil
           :reader context-controller-error-run-id))
  (:report (lambda (condition stream)
             (format stream "Context controller~@[ for Run ~A~] error: ~A"
                     (context-controller-error-run-id condition)
                     (or (agent-runtime-error-reason condition)
                         "context operation failed"))))
  (:documentation "Base condition for RFC-0009 context assembly and window failures."))

(define-condition context-source-failure (context-controller-error)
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
                         (agent-runtime-error-reason condition)
                         "source failure"))))
  (:documentation "Signaled when a context source cannot be assembled."))

(define-condition context-assembly-failure (context-controller-error)
  ()
  (:documentation "Signaled when a context snapshot cannot be assembled deterministically."))

(define-condition context-window-exceeded (context-controller-error)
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
  (:documentation "Signaled when assembled context exceeds the model input window."))

(define-condition context-provenance-error (context-controller-error)
  ()
  (:documentation "Signaled when context provenance metadata is invalid or missing."))

(define-condition context-compaction-failure (context-controller-error)
  ()
  (:documentation "Signaled when context compaction fails."))

(define-condition handoff-error (agent-runtime-error)
  ((handoff-id :initarg :handoff-id
               :initform nil
               :reader handoff-error-handoff-id)
   (parent-run-id :initarg :parent-run-id
                  :initform nil
                  :reader handoff-error-parent-run-id)
   (child-run-id :initarg :child-run-id
                 :initform nil
                 :reader handoff-error-child-run-id))
  (:report (lambda (condition stream)
             (format stream "Agent handoff ~A failed: ~A"
                     (or (handoff-error-handoff-id condition) "<unknown>")
                     (or (agent-runtime-error-reason condition)
                         "handoff failure"))))
  (:documentation "Base condition for RFC-0009 handoff/delegation failures."))

(define-condition invalid-handoff (handoff-error)
  ()
  (:documentation "Signaled when a handoff request or state is invalid."))

(define-condition handoff-acceptance-denied (handoff-error)
  ()
  (:documentation "Signaled when a target or policy does not accept a handoff."))

(define-condition handoff-cycle-error (handoff-error)
  ()
  (:documentation "Signaled when a delegation graph would contain a cycle."))

(define-condition handoff-depth-exceeded (handoff-error)
  ((depth :initarg :depth
          :initform nil
          :reader handoff-depth-exceeded-depth)
   (max-depth :initarg :max-depth
              :initform nil
              :reader handoff-depth-exceeded-max-depth))
  (:report (lambda (condition stream)
             (format stream "Handoff ~A exceeds maximum depth (depth ~A, max ~A)."
                     (or (handoff-error-handoff-id condition) "<unknown>")
                     (handoff-depth-exceeded-depth condition)
                     (handoff-depth-exceeded-max-depth condition))))
  (:documentation "Signaled when delegation depth exceeds the configured maximum."))

(define-condition handoff-cancelled (handoff-error)
  ()
  (:documentation "Signaled when a handoff observes cancellation."))
