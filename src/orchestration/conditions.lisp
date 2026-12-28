(in-package #:ailh-orchestration)

(define-condition orchestration-error (harness-error)
  ((run-id :initarg :run-id :initform nil
           :reader orchestration-error-run-id))
  (:documentation "Base condition for task, coordination, and subagent orchestration errors."))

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

;;; Task DAG conditions

(define-condition task-error (orchestration-error)
  ()
  (:documentation "Base condition for durable task DAG operations."))

(define-condition invalid-task (task-error)
  ((reason :initarg :reason
           :reader invalid-task-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid task: ~A" (invalid-task-reason condition))))
  (:documentation "Signaled when task input or status is malformed."))

(define-condition unknown-task (task-error)
  ((task-id :initarg :task-id
            :reader unknown-task-id))
  (:report (lambda (condition stream)
             (format stream "No task with id ~S exists." (unknown-task-id condition))))
  (:documentation "Signaled when a task id is not present in the projection."))

(define-condition duplicate-task (task-error)
  ((task-id :initarg :task-id
            :reader duplicate-task-id))
  (:report (lambda (condition stream)
             (format stream "A task with id ~S already exists." (duplicate-task-id condition))))
  (:documentation "Signaled when creating a task with an existing id."))

(define-condition task-revision-conflict (task-error)
  ((task-id :initarg :task-id
            :reader task-revision-conflict-task-id)
   (expected :initarg :expected
             :reader task-revision-conflict-expected)
   (current :initarg :current
            :reader task-revision-conflict-current))
  (:report (lambda (condition stream)
             (format stream "Task ~S revision conflict: expected ~S, current ~S."
                     (task-revision-conflict-task-id condition)
                     (task-revision-conflict-expected condition)
                     (task-revision-conflict-current condition))))
  (:documentation "Signaled when compare-and-set task update sees a stale revision."))

(define-condition invalid-task-transition (task-error)
  ((task-id :initarg :task-id
            :reader invalid-task-transition-task-id)
   (from :initarg :from
         :reader invalid-task-transition-from)
   (to :initarg :to
       :reader invalid-task-transition-to))
  (:report (lambda (condition stream)
             (format stream "Task ~A cannot transition from ~S to ~S."
                     (invalid-task-transition-task-id condition)
                     (invalid-task-transition-from condition)
                     (invalid-task-transition-to condition))))
  (:documentation "Signaled when a task state change violates the lifecycle table."))

(define-condition task-dependency-cycle (task-error)
  ((task-id :initarg :task-id
            :reader task-dependency-cycle-task-id)
   (task-ids :initarg :task-ids
             :reader task-dependency-cycle-task-ids))
  (:report (lambda (condition stream)
             (format stream "Task dependency cycle involving ~S: ~S."
                     (task-dependency-cycle-task-id condition)
                     (task-dependency-cycle-task-ids condition))))
  (:documentation "Signaled when blockedBy edges would form a cycle or self-dependency."))

;;; Planning and background job conditions

(define-condition planning-error (orchestration-error)
  ()
  (:documentation "Base condition for planning, todo, goal, and job operations."))

(define-condition invalid-planning-state (planning-error)
  ((reason :initarg :reason
           :reader invalid-planning-state-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid planning state: ~A"
                     (invalid-planning-state-reason condition))))
  (:documentation "Signaled when todo/plan/goal input is malformed."))

(define-condition background-job-error (planning-error)
  ()
  (:documentation "Base condition for background job host errors."))

(define-condition invalid-job (background-job-error)
  ((reason :initarg :reason
           :reader invalid-job-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid background job: ~A" (invalid-job-reason condition))))
  (:documentation "Signaled when a background job definition is malformed."))

(define-condition unknown-job (background-job-error)
  ((job-id :initarg :job-id
           :reader unknown-job-id))
  (:report (lambda (condition stream)
             (format stream "No background job with id ~S exists." (unknown-job-id condition))))
  (:documentation "Signaled when a job id is not registered."))

(define-condition duplicate-job (background-job-error)
  ((job-id :initarg :job-id
           :reader duplicate-job-id))
  (:report (lambda (condition stream)
             (format stream "A background job with id ~S already exists." (duplicate-job-id condition))))
  (:documentation "Signaled when registering a duplicate job id."))

;;; Managed subagent runtime conditions

(define-condition subagent-runtime-error (subagent-error)
  ()
  (:documentation "Base condition for named subagent providers and managed runs."))

(define-condition invalid-subagent-provider (subagent-runtime-error)
  ((reason :initarg :reason
           :reader invalid-subagent-provider-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid subagent provider: ~A"
                     (invalid-subagent-provider-reason condition))))
  (:documentation "Signaled when a subagent provider is malformed."))

(define-condition duplicate-subagent-provider (subagent-runtime-error)
  ((provider-id :initarg :provider-id
                :reader duplicate-subagent-provider-id))
  (:report (lambda (condition stream)
             (format stream "A subagent provider with id ~S is already registered."
                     (duplicate-subagent-provider-id condition))))
  (:documentation "Signaled when registering a duplicate provider id."))

(define-condition unknown-subagent-provider (subagent-runtime-error)
  ((provider-id :initarg :provider-id
                :reader unknown-subagent-provider-id))
  (:report (lambda (condition stream)
             (format stream "No subagent provider with id ~S is registered."
                     (unknown-subagent-provider-id condition))))
  (:documentation "Signaled when resolving an unregistered provider id."))

(define-condition subagent-capacity-exceeded (subagent-runtime-error)
  ((limit :initarg :limit
          :reader subagent-capacity-exceeded-limit)
   (active :initarg :active
           :reader subagent-capacity-exceeded-active))
  (:report (lambda (condition stream)
             (format stream "Subagent capacity exceeded (active ~D, limit ~D)."
                     (subagent-capacity-exceeded-active condition)
                     (subagent-capacity-exceeded-limit condition))))
  (:documentation "Signaled when max active subagents would be exceeded."))

(define-condition subagent-depth-exceeded (subagent-runtime-error)
  ((depth :initarg :depth
          :reader subagent-depth-exceeded-depth)
   (limit :initarg :limit
          :reader subagent-depth-exceeded-limit))
  (:report (lambda (condition stream)
             (format stream "Subagent depth ~D exceeds limit ~D."
                     (subagent-depth-exceeded-depth condition)
                     (subagent-depth-exceeded-limit condition))))
  (:documentation "Signaled when subagent nesting depth would exceed max depth."))

(define-condition unknown-managed-subagent (subagent-runtime-error)
  ((identifier :initarg :identifier
               :reader unknown-managed-subagent-identifier))
  (:report (lambda (condition stream)
             (format stream "No managed subagent matches ~S."
                     (unknown-managed-subagent-identifier condition))))
  (:documentation "Signaled when a managed subagent name/session id is unknown."))

(define-condition duplicate-managed-subagent (subagent-runtime-error)
  ((identifier :initarg :identifier
               :reader duplicate-managed-subagent-identifier))
  (:report (lambda (condition stream)
             (format stream "A managed subagent already uses name/session id ~S."
                     (duplicate-managed-subagent-identifier condition))))
  (:documentation "Signaled when a managed subagent name or session id is already in use."))


(define-condition invalid-orchestration-target (orchestration-error)
  ((reason :initarg :reason
           :reader invalid-orchestration-target-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid orchestration target: ~A"
                     (invalid-orchestration-target-reason condition))))
  (:documentation "Signaled when a durable log/handle target is malformed."))

;;; Orchestration runtime conditions

(define-condition orchestration-budget-exceeded (orchestration-error)
  ((budget-id :initarg :budget-id :reader orchestration-budget-exceeded-budget-id)
   (resource :initarg :resource :reader orchestration-budget-exceeded-resource)
   (limit :initarg :limit :initform nil :reader orchestration-budget-exceeded-limit)
   (used :initarg :used :initform nil :reader orchestration-budget-exceeded-used)
   (requested :initarg :requested :initform nil
              :reader orchestration-budget-exceeded-requested))
  (:report (lambda (condition stream)
             (format stream "Budget ~S exceeded ~(~A~) (limit ~S, used ~S, requested ~S)."
                     (orchestration-budget-exceeded-budget-id condition)
                     (orchestration-budget-exceeded-resource condition)
                     (orchestration-budget-exceeded-limit condition)
                     (orchestration-budget-exceeded-used condition)
                     (orchestration-budget-exceeded-requested condition))))
  (:documentation "Signaled when a hierarchical orchestration budget limit or deadline is exceeded."))

(define-condition delegation-error (orchestration-error)
  ()
  (:documentation "Base condition for delegation depth and handoff errors."))

(define-condition invalid-delegation-context (delegation-error)
  ((reason :initarg :reason :reader invalid-delegation-context-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid delegation context: ~A"
                     (invalid-delegation-context-reason condition))))
  (:documentation "Signaled when a delegation context is malformed."))

(define-condition delegation-depth-exceeded (delegation-error)
  ((depth :initarg :depth :reader delegation-depth-exceeded-depth)
   (limit :initarg :limit :reader delegation-depth-exceeded-limit))
  (:report (lambda (condition stream)
             (format stream "Delegation depth ~D exceeds limit ~D."
                     (delegation-depth-exceeded-depth condition)
                     (delegation-depth-exceeded-limit condition))))
  (:documentation "Signaled when delegation would exceed its nesting limit."))

(define-condition agent-descriptor-error (orchestration-error)
  ()
  (:documentation "Base condition for orchestration agent descriptors."))

(define-condition invalid-agent-descriptor (agent-descriptor-error)
  ((reason :initarg :reason :reader invalid-agent-descriptor-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent descriptor: ~A"
                     (invalid-agent-descriptor-reason condition))))
  (:documentation "Signaled when an orchestration agent descriptor is malformed."))

(define-condition duplicate-agent-descriptor (agent-descriptor-error)
  ((id :initarg :id :reader duplicate-agent-descriptor-id)
   (version :initarg :version :initform nil :reader duplicate-agent-descriptor-version))
  (:report (lambda (condition stream)
             (format stream "Agent descriptor ~S (~A) is already registered with different content."
                     (duplicate-agent-descriptor-id condition)
                     (or (duplicate-agent-descriptor-version condition) "any"))))
  (:documentation "Signaled when registering a conflicting agent descriptor id/version."))

(define-condition unknown-agent-descriptor (agent-descriptor-error)
  ((id :initarg :id :reader unknown-agent-descriptor-id))
  (:report (lambda (condition stream)
             (format stream "No agent descriptor matches ~S."
                     (unknown-agent-descriptor-id condition))))
  (:documentation "Signaled when resolving an unregistered agent descriptor."))

(define-condition message-router-error (orchestration-error)
  ()
  (:documentation "Base condition for orchestration message routing."))

(define-condition invalid-orchestration-message (message-router-error)
  ((reason :initarg :reason :reader invalid-orchestration-message-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid orchestration message: ~A"
                     (invalid-orchestration-message-reason condition))))
  (:documentation "Signaled when an orchestration message is malformed."))

(define-condition unknown-message-subscription (message-router-error)
  ((id :initarg :id :reader unknown-message-subscription-id))
  (:report (lambda (condition stream)
             (format stream "No message subscription matches ~S."
                     (unknown-message-subscription-id condition))))
  (:documentation "Signaled when removing an unknown message subscription."))

(define-condition handoff-error (delegation-error)
  ()
  (:documentation "Base condition for handoff requests."))

(define-condition invalid-handoff (handoff-error)
  ((reason :initarg :reason :reader invalid-handoff-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid handoff: ~A" (invalid-handoff-reason condition))))
  (:documentation "Signaled when a handoff request is malformed."))

(define-condition invalid-handoff-transition (handoff-error)
  ((id :initarg :id :reader invalid-handoff-transition-id)
   (from :initarg :from :reader invalid-handoff-transition-from)
   (to :initarg :to :reader invalid-handoff-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid handoff ~S transition from ~S to ~S."
                     (invalid-handoff-transition-id condition)
                     (invalid-handoff-transition-from condition)
                     (invalid-handoff-transition-to condition))))
  (:documentation "Signaled when a handoff status transition is not allowed."))

(define-condition unknown-handoff (handoff-error)
  ((id :initarg :id :reader unknown-handoff-id))
  (:report (lambda (condition stream)
             (format stream "No handoff with id ~S exists." (unknown-handoff-id condition))))
  (:documentation "Signaled when a handoff id is unknown."))

(define-condition orchestration-scheduler-error (orchestration-error)
  ()
  (:documentation "Base condition for orchestration scheduling."))

(define-condition invalid-orchestration-scheduler (orchestration-scheduler-error)
  ((reason :initarg :reason :reader invalid-orchestration-scheduler-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid orchestration scheduler: ~A"
                     (invalid-orchestration-scheduler-reason condition))))
  (:documentation "Signaled when scheduler configuration is malformed."))

(define-condition supervisor-error (orchestration-error)
  ()
  (:documentation "Base condition for supervisor operations."))

(define-condition invalid-supervisor (supervisor-error)
  ((reason :initarg :reason :reader invalid-supervisor-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid supervisor: ~A" (invalid-supervisor-reason condition))))
  (:documentation "Signaled when supervisor configuration is malformed."))

(define-condition duplicate-supervisor-child (supervisor-error)
  ((id :initarg :id :reader duplicate-supervisor-child-id))
  (:report (lambda (condition stream)
             (format stream "Supervisor child ~S already exists."
                     (duplicate-supervisor-child-id condition))))
  (:documentation "Signaled when delegating an existing supervisor child id."))

(define-condition unknown-supervisor-child (supervisor-error)
  ((id :initarg :id :reader unknown-supervisor-child-id))
  (:report (lambda (condition stream)
             (format stream "Supervisor child ~S does not exist."
                     (unknown-supervisor-child-id condition))))
  (:documentation "Signaled when a supervisor child id is unknown."))

(define-condition coordinator-error (orchestration-error)
  ()
  (:documentation "Base condition for orchestration coordinator operations."))

(define-condition invalid-coordinator (coordinator-error)
  ((reason :initarg :reason :reader invalid-coordinator-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid orchestration coordinator: ~A"
                     (invalid-coordinator-reason condition))))
  (:documentation "Signaled when coordinator input or state is malformed."))

;;; RFC-0011 shared blackboard conditions

(define-condition blackboard-error (orchestration-error)
  ()
  (:documentation "Base condition for shared blackboard and artifact operations."))

(define-condition invalid-blackboard (blackboard-error)
  ((reason :initarg :reason :reader invalid-blackboard-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid blackboard operation: ~A"
                     (invalid-blackboard-reason condition))))
  (:documentation "Signaled when a blackboard, artifact, or update is malformed."))

(define-condition unknown-blackboard-artifact (blackboard-error)
  ((artifact-id :initarg :artifact-id :reader unknown-blackboard-artifact-id))
  (:report (lambda (condition stream)
             (format stream "No shared artifact with id ~S exists."
                     (unknown-blackboard-artifact-id condition))))
  (:documentation "Signaled when reading an unknown blackboard artifact."))

(define-condition blackboard-version-conflict (blackboard-error)
  ((artifact-id :initarg :artifact-id
                :reader blackboard-version-conflict-artifact-id)
   (expected :initarg :expected
             :reader blackboard-version-conflict-expected)
   (current :initarg :current
            :reader blackboard-version-conflict-current))
  (:report (lambda (condition stream)
             (format stream "Blackboard artifact ~S version conflict: expected ~D, current ~D."
                     (blackboard-version-conflict-artifact-id condition)
                     (blackboard-version-conflict-expected condition)
                     (blackboard-version-conflict-current condition))))
  (:documentation "Signaled when an optimistic update uses a stale artifact version."))

(define-condition blackboard-access-denied (blackboard-error)
  ((artifact-id :initarg :artifact-id
                :reader blackboard-access-denied-artifact-id)
   (reader :initarg :reader :reader blackboard-access-denied-reader))
  (:report (lambda (condition stream)
             (format stream "Reader ~S is not allowed to read blackboard artifact ~S."
                     (blackboard-access-denied-reader condition)
                     (blackboard-access-denied-artifact-id condition))))
  (:documentation "Signaled when a blackboard read violates the artifact access policy."))

;;; RFC-0011 result aggregation conditions

(define-condition invalid-agent-result (orchestration-error)
  ((reason :initarg :reason :reader invalid-agent-result-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent result: ~A"
                     (invalid-agent-result-reason condition))))
  (:documentation "Signaled when an agent result or result set is malformed."))

(define-condition aggregation-conflict (orchestration-error)
  ((conflicts :initarg :conflicts
              :reader aggregation-conflict-conflicts))
  (:report (lambda (condition stream)
             (format stream "Result aggregation conflict: ~S."
                     (aggregation-conflict-conflicts condition))))
  (:documentation "Signaled when conflict policy requires failing on conflicting results."))

;;; RFC-0011 coordination strategy conditions

(define-condition coordination-error (orchestration-error)
  ()
  (:documentation "Base condition for coordination strategies."))

(define-condition invalid-coordination (coordination-error)
  ((reason :initarg :reason :reader invalid-coordination-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid coordination operation: ~A"
                     (invalid-coordination-reason condition))))
  (:documentation "Signaled when a coordination request, plan, or strategy is malformed."))

(define-condition invalid-coordination-transition (coordination-error)
  ((id :initarg :id :reader invalid-coordination-transition-id)
   (from :initarg :from :reader invalid-coordination-transition-from)
   (to :initarg :to :reader invalid-coordination-transition-to))
  (:report (lambda (condition stream)
             (format stream "Invalid coordination transition for ~S from ~S to ~S."
                     (invalid-coordination-transition-id condition)
                     (invalid-coordination-transition-from condition)
                     (invalid-coordination-transition-to condition))))
  (:documentation "Signaled when a coordination run or group transition is not allowed."))

;;; RFC-0011 agent group conditions

(define-condition agent-group-error (orchestration-error)
  ()
  (:documentation "Base condition for agent group operations."))

(define-condition agent-selection-denied (coordination-error)
  ((reason :initarg :reason :reader agent-selection-denied-reason)
   (agent-id :initarg :agent-id :initform nil
             :reader agent-selection-denied-agent-id)
   (task-id :initarg :task-id :initform nil
            :reader agent-selection-denied-task-id)
   (decision :initarg :decision :initform nil
             :reader agent-selection-denied-decision)
   (denied-agent-ids :initarg :denied-agent-ids :initform nil
                     :reader agent-selection-denied-denied-agent-ids))
  (:report (lambda (condition stream)
             (format stream "Agent selection denied~@[ for ~S~]~@[ on task ~S~]: ~A"
                     (agent-selection-denied-agent-id condition)
                     (agent-selection-denied-task-id condition)
                     (or (agent-selection-denied-reason condition)
                         "security or budget policy rejected all candidates"))))
  (:documentation "Signaled when Security Manager policy or execution budget feedback denies agent selection."))

(define-condition invalid-agent-group (agent-group-error)
  ((reason :initarg :reason :reader invalid-agent-group-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent group: ~A"
                     (invalid-agent-group-reason condition))))
  (:documentation "Signaled when an agent group definition or membership is malformed."))

(define-condition duplicate-agent-group (agent-group-error)
  ((group-id :initarg :group-id :reader duplicate-agent-group-id))
  (:report (lambda (condition stream)
             (format stream "Agent group ~S is already registered."
                     (duplicate-agent-group-id condition))))
  (:documentation "Signaled when registering a duplicate agent group id."))

(define-condition unknown-agent-group (agent-group-error)
  ((group-id :initarg :group-id :reader unknown-agent-group-id))
  (:report (lambda (condition stream)
             (format stream "No agent group with id ~S is registered."
                     (unknown-agent-group-id condition))))
  (:documentation "Signaled when finding an unknown agent group id."))

(define-condition invalid-agent-group-transition (agent-group-error)
  ((group-id :initarg :group-id
             :reader invalid-agent-group-transition-group-id)
   (from :initarg :from :reader invalid-agent-group-transition-from)
   (to :initarg :to :reader invalid-agent-group-transition-to)
   (reason :initarg :reason :initform nil
           :reader invalid-agent-group-transition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid agent group ~S transition from ~S to ~S~@[ (~A)~]."
                     (invalid-agent-group-transition-group-id condition)
                     (invalid-agent-group-transition-from condition)
                     (invalid-agent-group-transition-to condition)
                     (invalid-agent-group-transition-reason condition))))
  (:documentation "Signaled when an agent group lifecycle or membership transition is not allowed."))

;;; RFC-0011 target condition surface and recovery restarts

(define-condition agent-not-registered (agent-descriptor-error)
  ((agent-id :initarg :id :initform nil :reader agent-not-registered-agent-id)
   (reason :initarg :reason :initform nil :reader agent-not-registered-reason))
  (:report (lambda (condition stream)
             (format stream "Agent ~S is not registered~@[ (~A)~]."
                     (agent-not-registered-agent-id condition)
                     (agent-not-registered-reason condition))))
  (:documentation "Signaled when an agent definition is not registered."))

(define-condition agent-unavailable (agent-descriptor-error)
  ((agent-id :initarg :id :initform nil :reader agent-unavailable-agent-id)
   (reason :initarg :reason :initform nil :reader agent-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Agent ~S is unavailable~@[ (~A)~]."
                     (agent-unavailable-agent-id condition)
                     (agent-unavailable-reason condition))))
  (:documentation "Signaled when an agent is registered but cannot accept work."))

(define-condition task-dependency-error (task-error)
  ((task-id :initarg :task-id :initform nil :reader task-dependency-error-task-id)
   (dependency-id :initarg :dependency-id :initform nil
                  :reader task-dependency-error-dependency-id)
   (reason :initarg :reason :initform nil :reader task-dependency-error-reason))
  (:report (lambda (condition stream)
             (format stream "Task ~S dependency error~@[ on ~S~]~@[ (~A)~]."
                     (task-dependency-error-task-id condition)
                     (task-dependency-error-dependency-id condition)
                     (task-dependency-error-reason condition))))
  (:documentation "Signaled when a task dependency is missing or invalid."))

(define-condition task-cycle-detected (task-dependency-cycle)
  ()
  (:documentation "Signaled when task dependencies contain a cycle."))

(define-condition task-assignment-failed (task-error)
  ((task-id :initarg :task-id :initform nil :reader task-assignment-failed-task-id)
   (agent-id :initarg :agent-id :initform nil :reader task-assignment-failed-agent-id)
   (reason :initarg :reason :initform nil :reader task-assignment-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Task ~S assignment to ~S failed~@[ (~A)~]."
                     (task-assignment-failed-task-id condition)
                     (task-assignment-failed-agent-id condition)
                     (task-assignment-failed-reason condition))))
  (:documentation "Signaled when a task cannot be assigned to an agent."))

(define-condition message-delivery-failed (message-router-error)
  ((message-id :initarg :message-id :initform nil
               :reader message-delivery-failed-message-id)
   (reason :initarg :reason :initform nil :reader message-delivery-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Message ~S delivery failed~@[ (~A)~]."
                     (message-delivery-failed-message-id condition)
                     (message-delivery-failed-reason condition))))
  (:documentation "Signaled when message delivery or acknowledgement fails."))

(define-condition message-expired (message-router-error)
  ((message-id :initarg :message-id :initform nil :reader message-expired-message-id)
   (expires-at :initarg :expires-at :initform nil :reader message-expired-expires-at)
   (now :initarg :now :initform nil :reader message-expired-now))
  (:report (lambda (condition stream)
             (format stream "Message ~S expired at ~S (now ~S)."
                     (message-expired-message-id condition)
                     (message-expired-expires-at condition)
                     (message-expired-now condition))))
  (:documentation "Signaled when a message has passed its expiration time."))

(define-condition coordination-budget-exceeded (orchestration-budget-exceeded)
  ()
  (:documentation "Signaled when a coordination run exceeds its budget."))

(define-condition delegation-denied (delegation-error)
  ((agent-id :initarg :agent-id :initform nil :reader delegation-denied-agent-id)
   (reason :initarg :reason :initform nil :reader delegation-denied-reason)
   (requested-capabilities :initarg :requested-capabilities :initform nil
                           :reader delegation-denied-requested-capabilities))
  (:report (lambda (condition stream)
             (format stream "Delegation to ~S denied~@[ (~A)~]."
                     (delegation-denied-agent-id condition)
                     (delegation-denied-reason condition))))
  (:documentation "Signaled when capability delegation policy denies a handoff or delegation."))

(define-condition handoff-failed (handoff-error)
  ((reason :initarg :reason :initform nil :reader handoff-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Handoff failed: ~A"
                     (or (handoff-failed-reason condition) "unknown reason"))))
  (:documentation "Signaled when handoff coordination cannot complete."))

(define-condition aggregation-failed (orchestration-error)
  ((reason :initarg :reason :initform nil :reader aggregation-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Result aggregation failed: ~A"
                     (or (aggregation-failed-reason condition) "unknown reason"))))
  (:documentation "Signaled when result aggregation cannot produce a valid result."))

(define-condition agent-group-unavailable (agent-group-error)
  ((group-id :initarg :group-id :initform nil :reader agent-group-unavailable-group-id)
   (reason :initarg :reason :initform nil :reader agent-group-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Agent group ~S is unavailable~@[ (~A)~]."
                     (agent-group-unavailable-group-id condition)
                     (agent-group-unavailable-reason condition))))
  (:documentation "Signaled when an agent group cannot accept coordination work."))

(define-condition task-result-invalid (task-error)
  ((reason :initarg :reason :initform nil :reader task-result-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Task result is invalid: ~A"
                     (or (task-result-invalid-reason condition) "unknown reason"))))
  (:documentation "Signaled when a task result fails validation."))
