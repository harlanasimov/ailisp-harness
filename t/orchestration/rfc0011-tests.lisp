(in-package #:ailh-tests)

(in-suite :ailh-rfc0011)

(defclass rfc0011-test-loop (ailh-agent-runtime:agent-loop)
  ((steps :initform 0 :accessor rfc0011-test-loop-steps)))

(defmethod ailh-agent-protocol:agent-loop-initialize ((loop rfc0011-test-loop) run)
  (declare (ignore loop run))
  :initialized)

(defmethod ailh-agent-protocol:agent-loop-step ((loop rfc0011-test-loop) run)
  (incf (rfc0011-test-loop-steps loop))
  (list :outcome :completed
        :value (list :agent (ailh-agent-protocol:run-agent-id run))
        :usage (list :tokens 3 :model-invocations 1)))

(defmethod ailh-agent-protocol:agent-loop-continue-p ((loop rfc0011-test-loop)
                                                      run step result)
  (declare (ignore loop run step))
  (getf result :outcome))

(test rfc0011-message-protocol-routing-delivery-and-dead-letters
  (let* ((log (make-session-log))
         (router (make-message-router :target log))
         (received '()))
    (message-router-register-agent router :worker
                                   :capabilities '(:research)
                                   :groups '(:team)
                                   :roles '(:worker))
    (message-router-register-agent router :other
                                   :capabilities '(:analysis)
                                   :groups '(:team)
                                   :roles '(:worker))
    (message-router-register-group router :team '(:worker :other))
    (message-router-register-task-agent router "task-routed" :other)
    (let ((subscription
            (subscribe-agent-messages
             router :worker
             (lambda (message)
               (push (orchestration-message-id message) received)))))
      (is (not (null subscription))))
    (let* ((message (make-agent-message
                     :id "m1"
                     :sender-agent-id :boss
                     :recipient-agent-id :worker
                     :message-type :request
                     :content-type "application/json"
                     :trust-level :trusted
                     :task-id "t1"
                     :run-id "run-1"
                     :correlation-id "corr-1"
                     :causation-id "cause-1"
                     :conversation-id "conv-1"
                     :payload '(:objective "research")
                     :metadata '(:priority 1)))
           (result (send-agent-message router message)))
      (is (typep message 'agent-message))
      (is (eq :request (orchestration-message-kind message)))
      (is (eq :request (orchestration-message-message-type message)))
      (is (eq :worker (orchestration-message-recipient-agent-id message)))
      (is (string= "corr-1" (orchestration-message-correlation-id message)))
      (is (string= "t1" (orchestration-message-task-id message)))
      (is (string= "run-1" (orchestration-message-run-id message)))
      (is (string= "application/json" (orchestration-message-content-type message)))
      (is (eq :trusted (orchestration-message-trust-level message)))
      (is (equal '(:objective "research") (orchestration-message-payload message)))
      (is (string= "m1" (agent-message-id message)))
      (is (eq :request (agent-message-message-type message)))
      (is (eq :request (orchestration-message-message-type message)))
      (is (eq :boss (agent-message-sender-agent-id message)))
      (is (eq :worker (agent-message-recipient-agent-id message)))
      (is (equal '(:objective "research") (agent-message-payload message)))
      (is (equal '(:priority 1) (agent-message-metadata message)))
      (is (null (agent-message-created-at message)))
      (is (equal (orchestration-message-timestamp message)
                 (orchestration-message-created-at message)))
      (is (equal '(:worker) (getf result :recipients)))
      (is (= 1 (getf result :sequence)))
      (is (= 1 (length received)))
      (is (equal '("m1") received))
      (let ((duplicate (send-agent-message router message)))
        (is (getf duplicate :duplicate-p))
        (is (= 0 (getf duplicate :enqueued-count))))
      (is (= 1 (length received)))
      (let ((got (receive-agent-message router :worker)))
        (is (not (null got)))
        (is (string= "m1" (orchestration-message-id got)))
        (is (eq :received
                (getf (message-router-receipt router "m1" :worker) :status)))
        (is (not (null (retry-agent-message router "m1"))))
        (is (string= "m1"
                     (orchestration-message-id
                      (receive-agent-message router :worker))))
        (let ((ack (acknowledge-agent-message router "m1" :worker)))
          (is (eq :acknowledged (getf ack :status)))
          (is (getf ack :acked-p)))
        (is (null (retry-agent-message router "m1")))
        (signals message-delivery-failed
          (acknowledge-agent-message router "missing-message" :worker))))
    ;; Group routing fans out to each group member.
    (let* ((group-message (make-agent-message
                           :id "g1"
                           :sender-agent-id :boss
                           :recipient-group-id :team
                           :message-type :inform
                           :payload "group"))
           (result (send-agent-message router group-message)))
      (is (member :worker (getf result :recipients) :test #'equal))
      (is (member :other (getf result :recipients) :test #'equal))
      (is (string= "g1"
                   (orchestration-message-id
                    (receive-agent-message router :worker))))
      (is (string= "g1"
                   (orchestration-message-id
                    (receive-agent-message router :other)))))
    ;; Capability-based routing resolves capable registered agents.
    (let* ((capability-message (make-agent-message
                                :id "cap1"
                                :sender-agent-id :boss
                                :task-id "unmapped-task"
                                :message-type :request
                                :payload "cap"
                                :metadata '(:required-capabilities (:research))))
           (result (send-agent-message router capability-message)))
      (is (equal '(:worker) (getf result :recipients)))
      (is (string= "cap1"
                   (orchestration-message-id
                    (receive-agent-message router :worker)))))
    ;; Task-based routing uses registered task assignment.
    (let* ((task-message (make-agent-message
                          :id "task1"
                          :sender-agent-id :boss
                          :task-id "task-routed"
                          :message-type :request
                          :payload "task"))
           (result (send-agent-message router task-message)))
      (is (member :other (getf result :recipients) :test #'equal))
      (is (string= "task1"
                   (orchestration-message-id
                    (receive-agent-message router :other)))))
    ;; Ordering scope sequences are monotonic per conversation.
    (let ((first (send-agent-message
                  router (make-agent-message
                          :id "o1" :sender-agent-id :boss
                          :recipient-agent-id :worker :message-type :inform
                          :conversation-id "ordered" :payload 1)))
          (second (send-agent-message
                   router (make-agent-message
                           :id "o2" :sender-agent-id :boss
                           :recipient-agent-id :worker :message-type :inform
                           :conversation-id "ordered" :payload 2))))
      (is (= 1 (getf first :sequence)))
      (is (= 2 (getf second :sequence))))
    ;; Expired messages signal MESSAGE-EXPIRED and are dead-lettered.
    (signals message-expired
      (send-agent-message
       router (make-agent-message
               :id "expired-1" :sender-agent-id :boss
               :recipient-agent-id :worker :message-type :inform
               :expires-at 0 :payload "old")))
    (is (some (lambda (entry)
                (equal "expired-1" (getf entry :message-id)))
              (message-router-dead-letters router)))
    (let ((entry (dead-letter-message router "m1" "manual dead-letter")))
      (is (string= "m1" (getf entry :message-id)))
      (is (string= "manual dead-letter" (getf entry :reason))))
    (is (> (length (message-router-dead-letters router)) 1))
    (is (> (length (project-agent-messages log)) 0))
    (is (> (length (project-agent-messages log :message-id "m1")) 0))
    (signals invalid-orchestration-message
      (make-agent-message :id "" :sender-agent-id :a :recipient-agent-id :b
                          :message-type :request))
    (let ((created (make-agent-message
                    :id "created-1" :sender-agent-id :a
                    :recipient-agent-id :worker :message-type :inform
                    :created-at 42)))
      (is (= 42 (agent-message-created-at created)))
      (is (= 42 (getf (orchestration-message-data created) :created-at))))
    (signals invalid-orchestration-message
      (make-agent-message :id "conflict" :sender :a :sender-agent-id :b
                          :recipient-agent-id :worker :message-type :request))
    (signals invalid-orchestration-message
      (make-agent-message :id "time-conflict" :sender-agent-id :a
                          :recipient-agent-id :worker :message-type :inform
                          :timestamp 1 :created-at 2))))

(test rfc0011-task-plans-assignments-and-task-api
  (let* ((registry
           (make-agent-descriptor-registry
            :descriptors
            (list (make-agent-descriptor :id :analyst
                                         :capabilities '(:analysis))
                  (make-agent-descriptor :id :worker
                                         :capabilities '(:work)))))
         (log (make-session-log))
         (budget (make-orchestration-budget :id :coord-budget :max-turns 5))
         (coordinator
           (make-orchestration-coordinator
            :id "plan-coordinator" :log log :agent-registry registry
            :budget budget)))
    (let ((root (create-task coordinator (list :id "root" :title "Root"))))
      (is (string= "root" (task-id root)))
      (is (eq :queued (task-status (submit-task coordinator "root")))))
    (let* ((task-spec
             (list :id "root" :title "Root"
                   :subtasks (list (list :id "a" :title "A"
                                         :required-capabilities '(:analysis)
                                         :resource-requirements
                                         (list :model-class :fast
                                               :max-tool-concurrency 1))
                                   (list :id "b" :title "B"
                                         :blocked-by '("a")))))
           (context
             (list :assignments
                   (list (make-task-assignment
                          :task-id "a" :agent-id :analyst
                          :capability-grants '(:analysis))))))
      (let* ((plan (decompose-task coordinator task-spec context))
             (validated (validate-task-plan coordinator plan context)))
        (is (= 2 (length (task-plan-tasks plan))))
        (is (= 1 (length (task-plan-dependencies plan))))
        (is (eq :validated (task-plan-status validated)))
        (commit-task-plan coordinator validated context)
        (is (eq :committed (task-plan-status validated)))
        (is (member "a"
                    (mapcar #'task-id (task-store-query
                                       (coordinator-task-store coordinator)
                                       :ready-only t))
                    :test #'equal))
        (is (equal '("a") (task-blocked-by
                           (task-store-find (coordinator-task-store coordinator) "b"))))
        (is (eq :analyst
                (task-assigned-agent-id
                 (task-store-find (coordinator-task-store coordinator) "a"))))
        (let ((requirements
                (getf (task-metadata
                       (task-store-find (coordinator-task-store coordinator) "a"))
                      :resource-requirements)))
          (is (eq :fast (getf requirements :model-class)))
          (is (= 1 (getf requirements :max-tool-concurrency))))
        (is (equal '(:analysis)
                   (getf (task-metadata
                          (task-store-find (coordinator-task-store coordinator) "a"))
                         :required-capabilities)))
        (let ((assignments (coordinator-assignments coordinator)))
          (is (= 1 (length assignments)))
          (is (string= "a" (task-assignment-task-id (first assignments))))
          (is (eq :analyst (task-assignment-agent-id (first assignments)))))
        (is (= 1 (length (project-task-plans log))))
        (let* ((data (task-plan-to-plist validated))
               (restored (task-plan-from-plist data)))
          (is (equal (task-plan-id validated) (task-plan-id restored)))
          (is (= 2 (length (task-plan-tasks restored)))))))
    (signals task-cycle-detected
      (validate-task-plan
       coordinator
       (make-task-plan
        :root-task-id "root"
        :tasks (list (list :id "x" :title "X" :blocked-by '("y"))
                     (list :id "y" :title "Y" :blocked-by '("x"))))))
    (signals task-dependency-error
      (validate-task-plan
       coordinator
       (make-task-plan
        :root-task-id "root"
        :tasks (list (list :id "x" :title "X" :blocked-by '("missing"))))))
    (signals agent-not-registered
      (validate-task-plan
       coordinator
       (make-task-plan
        :root-task-id "root"
        :tasks (list (list :id "x" :title "X"))
        :assignments (list (list :task-id "x" :agent-id :missing)))))
    (signals task-assignment-failed
      (validate-task-plan
       coordinator
       (make-task-plan
        :root-task-id "root"
        :tasks (list (list :id "x" :title "X"
                           :required-capabilities '(:macro)))
        :assignments (list (list :task-id "x" :agent-id :analyst)))))
    (signals coordination-budget-exceeded
      (validate-task-plan
       coordinator
       (make-task-plan
        :root-task-id "root"
        :tasks (list (list :id "x" :title "X"))
        :budget (make-orchestration-budget :id :plan-budget :max-turns 6))))
    (let ((resourced (create-task
                      coordinator
                      (list :id "resourced" :title "Resourced"
                            :resource-requirements (list :model-class :fast)
                            :priority 5))))
      (is (eq :fast
              (getf (getf (task-metadata resourced) :resource-requirements)
                    :model-class)))
      (is (= 5 (getf (task-metadata resourced) :priority))))
    (let* ((task (create-task coordinator (list :id "retry" :title "Retry")))
           (assignment (assign-task coordinator (task-id task) :analyst)))
      (is (eq :analyst (task-assignment-agent-id assignment)))
      (is (eq :assigned (task-status (get-task coordinator "retry"))))
      (task-store-start (coordinator-task-store coordinator) "retry")
      (task-store-fail (coordinator-task-store coordinator) "retry"
                       (list :type :test :message "failed"))
      (is (eq :queued (task-status (retry-task coordinator "retry"))))
      (is (null (get-task-result coordinator "retry")))
      (task-store-assign (coordinator-task-store coordinator) "retry"
                         :agent-id :analyst)
      (task-store-start (coordinator-task-store coordinator) "retry")
      (task-store-complete (coordinator-task-store coordinator) "retry" "done")
      (is (string= "done"
                   (task-result-content
                    (get-task-result coordinator "retry")))))
    ;; Optional RFC-0010 task-service mirroring.
    (let* ((service (ailh-task:make-task-service))
           (service-coordinator
             (make-orchestration-coordinator
              :id "service-coordinator" :agent-registry registry
              :task-service service)))
      (create-task service-coordinator (list :id "svc-task" :title "Service Task"))
      (is (eq :created (ailh-task:task-state
                        (ailh-task:get-task service "svc-task"))))
      (assign-task service-coordinator "svc-task" :worker)
      (is (member (ailh-task:task-state
                   (ailh-task:get-task service "svc-task"))
                  '(:ready :running) :test #'eq))
      (is (eq service (coordinator-task-service service-coordinator))))))

(test rfc0011-group-dsl-and-descriptor-target-fields
  (let ((definition
          (define-agent-group research-team
            (:version "0.1.0")
            (:coordination :hierarchical)
            (:coordinator research-coordinator)
            (:members research-agent analysis-agent)
            (:policy (:max-concurrency 3) (:max-delegation-depth 2))
            (:aggregation :reviewer-approval))))
    (is (eq 'research-team (getf definition :id)))
    (is (equal "0.1.0" (getf definition :version)))
    (is (eq :hierarchical (getf definition :coordination)))
    (is (eq 'research-coordinator (getf definition :coordinator)))
    (is (equal '(research-agent analysis-agent) (getf definition :members)))
    (is (equal '(:max-concurrency 3 :max-delegation-depth 2)
               (getf definition :policy)))
    (is (eq :reviewer-approval (getf definition :aggregation)))
    (signals invalid-agent-group
      (macroexpand-1 '(define-agent-group bad-group (:unknown 1))))
    (signals invalid-agent-group
      (macroexpand-1 '(define-agent-group bad-group (:members)))))
  (let* ((requirements (make-task-resource-requirements
                        :model-class :fast :max-tool-concurrency 2))
         (descriptor (make-agent-descriptor
                      :id :typed :agent-type :analyst
                      :capabilities '(:analysis)
                      :input-schema '(:type :object)
                      :output-schema '(:type :object)
                      :resource-requirements requirements)))
    (is (eq :analyst (agent-descriptor-type descriptor)))
    (is (equal '(:type :object)
               (agent-descriptor-input-schema descriptor)))
    (is (typep (agent-descriptor-resource-requirements descriptor)
               'task-resource-requirements))
    (is (= 2 (task-resource-requirements-max-tool-concurrency
              (agent-descriptor-resource-requirements descriptor))))
    (let* ((data (agent-descriptor-data descriptor))
           (restored (agent-descriptor-from-data data)))
      (is (agent-descriptor-valid-p restored))
      (is (eq :analyst (agent-descriptor-type restored)))
      (is (equal '(:type :object)
                 (agent-descriptor-output-schema restored)))
      (is (= 2 (task-resource-requirements-max-tool-concurrency
                (agent-descriptor-resource-requirements restored)))))
    (let* ((definition (agent-descriptor-to-definition descriptor))
           (converted (agent-definition-to-descriptor definition)))
      (is (eq :analyst (agent-descriptor-type converted)))
      (is (equal '(:type :object)
                 (agent-descriptor-input-schema converted)))
      (is (equal '(:type :object)
                 (agent-descriptor-output-schema converted)))
      (is (= 2 (task-resource-requirements-max-tool-concurrency
                (agent-descriptor-resource-requirements converted)))))))

(test rfc0011-budget-dimensions-and-coordination-budget
  (let ((budget (make-coordination-budget
                 :id :coord-budget :max-child-tasks 2 :max-agent-runs 3
                 :max-model-requests 4 :max-input-tokens 100
                 :max-output-tokens 50 :max-tool-calls 5
                 :max-wall-clock 10 :max-recursion-depth 2 :now 0)))
    (is (typep budget 'coordination-budget))
    (is (= 2 (budget-limit budget :child-tasks)))
    (is (= 3 (budget-limit budget :agent-runs)))
    (is (= 4 (budget-limit budget :model-requests)))
    (is (= 100 (budget-limit budget :input-tokens)))
    (is (= 50 (budget-limit budget :output-tokens)))
    (is (= 2 (budget-limit budget :recursion-depth)))
    (is (= 2 (coordination-budget-max-child-tasks budget)))
    (is (= 3 (coordination-budget-max-agent-runs budget)))
    (is (= 4 (coordination-budget-max-model-requests budget)))
    (is (= 100 (coordination-budget-max-input-tokens budget)))
    (is (= 50 (coordination-budget-max-output-tokens budget)))
    (is (= 5 (coordination-budget-max-tool-calls budget)))
    (is (= 10 (coordination-budget-max-wall-clock budget)))
    (is (= 2 (coordination-budget-max-recursion-depth budget)))
    (is (= 10 (budget-deadline budget)))
    (charge-budget budget :child-tasks :now 0)
    (is (= 1 (budget-remaining budget :child-tasks)))
    (charge-budget budget :input-tokens :amount 25 :now 0)
    (is (= 75 (budget-remaining budget :input-tokens)))
    (signals orchestration-budget-exceeded
      (charge-budget budget :output-tokens :amount 51 :now 0))
    (is (budget-expired-p budget :now 10))
    (let* ((child (budget-child budget :id :child
                                :max-agent-runs 2 :now 1))
           (data (budget-data budget)))
      (is (= 2 (budget-limit child :agent-runs)))
      (charge-budget child :agent-runs :now 1)
      (is (= 1 (budget-used budget :agent-runs)))
      (is (= 1 (budget-used child :agent-runs)))
      (is (eq :coord-budget (getf data :id))))))

(test rfc0011-scheduler-policies-resources-and-deadlines
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (scheduler (make-orchestration-scheduler :policy :deadline)))
    (task-store-create store :id "late" :title "Late" :deadline 50)
    (task-store-create store :id "early" :title "Early" :deadline 10)
    (is (equal '("early" "late")
               (mapcar #'task-id (scheduler-plan scheduler store)))))
  (let* ((store (make-task-store :log (make-session-log)))
         (scheduler (make-orchestration-scheduler
                     :policy :capability
                     :agent-capabilities (list :a '(:research)))))
    (task-store-create store :id "capable" :title "Capable"
                       :assigned-agent-id :a
                       :metadata '(:required-capabilities (:research)))
    (task-store-create store :id "incapable" :title "Incapable"
                       :assigned-agent-id :a
                       :metadata '(:required-capabilities (:macro)))
    (is (equal '("capable")
               (mapcar #'task-id (scheduler-plan scheduler store)))))
  (let* ((store (make-task-store :log (make-session-log)))
         (scheduler (make-orchestration-scheduler
                     :policy :resource
                     :resource-limits '(:model-classes (:fast)
                                        :max-tool-concurrency 2))))
    (task-store-create store :id "fast" :title "Fast"
                       :metadata '(:resource-requirements
                                   (:model-class :fast :max-tool-concurrency 1)))
    (task-store-create store :id "slow" :title "Slow"
                       :metadata '(:resource-requirements
                                   (:model-class :slow)))
    (is (equal '("fast")
               (mapcar #'task-id (scheduler-plan scheduler store)))))
  (let* ((store (make-task-store :log (make-session-log)))
         (scheduler (make-orchestration-scheduler
                     :max-concurrent 3 :max-concurrent-per-agent 1)))
    (task-store-create store :id "a1" :title "A1" :assigned-agent-id :a)
    (task-store-create store :id "a2" :title "A2" :assigned-agent-id :a)
    (task-store-create store :id "b1" :title "B1" :assigned-agent-id :b)
    (is (equal '("a1" "b1")
               (mapcar #'task-id (scheduler-plan scheduler store)))))
  (let* ((store (make-task-store :log (make-session-log)))
         (scheduler (make-orchestration-scheduler :policy :deadline)))
    (task-store-create store :id "expired" :title "Expired" :deadline 5)
    (let ((summary (scheduler-run-wave
                    scheduler store
                    (lambda (task context)
                      (declare (ignore task context))
                      "never")
                    :now 10)))
      (is (= 1 (length (getf summary :results))))
      (is (eq :failed (getf (first (getf summary :results)) :status)))
      (is (eq :failed (task-status (task-store-find store "expired")))))))

(test rfc0011-supervisor-restart-policies
  (let* ((log (make-session-log))
         (supervisor (make-supervisor
                      :id "retry-supervisor" :target log
                      :policy :limited-retry :max-restarts 1))
         (child (supervisor-delegate supervisor "c1" :task "retry me"))
         (attempts 0))
    (supervisor-run-child
     supervisor "c1"
     (lambda (context)
       (declare (ignore context))
       (incf attempts)
       (if (= attempts 1)
           (error "first attempt failed")
           :retried-ok)))
    (is (= 2 attempts))
    (is (eq :completed (supervisor-child-status child)))
    (is (= 1 (supervisor-child-restart-count child)))
    (is (eq :retried-ok (supervisor-child-result child)))
    (is (not (null (supervisor-child-started-at child))))
    (is (not (null (supervisor-child-settled-at child)))))
  (let* ((supervisor (make-supervisor :id "never-supervisor"
                                      :policy :never-restart))
         (child (supervisor-delegate supervisor "c" :task "fail once"))
         (attempts 0))
    (supervisor-run-child
     supervisor "c"
     (lambda (context)
       (declare (ignore context))
       (incf attempts)
       (error "always fails")))
    (is (= 1 attempts))
    (is (eq :failed (supervisor-child-status child)))
    (is (= 0 (supervisor-child-restart-count child))))
  (let* ((supervisor (make-supervisor
                      :id "manual-supervisor" :policy :manual-recovery))
         (child (supervisor-delegate supervisor "c" :task "manual")))
    (supervisor-run-child
     supervisor "c"
     (lambda (context)
       (declare (ignore context))
       (error "needs operator")))
    (is (eq :failed (supervisor-child-status child))))
  (let* ((supervisor (make-supervisor :id "stuck-supervisor"))
         (child (supervisor-delegate supervisor "running" :task "long")))
    (setf (supervisor-child-status child) :running
          (supervisor-child-started-at child) 100)
    (is (equal '("running")
               (mapcar #'supervisor-child-id
                       (supervisor-detect-stuck-children
                        supervisor :now 150 :timeout 30))))
    (is (null (supervisor-detect-stuck-children
               supervisor :now 110 :timeout 30)))
    (is (string= "stuck-supervisor"
                 (getf (supervisor-health supervisor) :id)))
    (is (eq :healthy (getf (supervisor-health supervisor) :status)))))

(test rfc0011-capability-delegation-and-tenant-isolation
  (is (equal '(:research :write)
             (effective-delegated-capabilities
              '(:research :write :admin) '(:research :write)
              '(:research :write :read))))
  (is (null (effective-delegated-capabilities
             '(:admin) '(:research) '(:admin :research))))
  (signals delegation-denied
    (check-capability-delegation
     '(:admin) '(:research :admin) '(:research) '(:research :admin)
     :agent-id :worker))
  (let* ((registry
           (make-agent-descriptor-registry
            :descriptors
            (list (make-agent-descriptor
                   :id :worker :capabilities '(:research :read)))))
         (handoff (request-handoff
                   registry :boss :worker "analyze"
                   :parent-capabilities '(:research :write)
                   :delegation-policy '(:research)
                   :capability-grants '(:research)
                   :required-capabilities '(:research))))
    (is (equal '(:research) (handoff-capability-grants handoff)))
    (is (null (handoff-run-id handoff))))
  (let* ((registry
           (make-agent-descriptor-registry
            :descriptors
            (list (make-agent-descriptor
                   :id :worker :capabilities '(:research :read)))))
         (handoff (agent-handoff
                   :boss :worker
                   :task "handoff"
                   :registry registry
                   :parent-capabilities '(:research :write)
                   :policy '(:research))))
    (is (equal '(:research) (handoff-capability-grants handoff)))
    (is (eq :worker (handoff-to-agent handoff))))
  (let* ((registry
           (make-agent-descriptor-registry
            :descriptors
            (list (make-agent-descriptor :id :worker
                                         :capabilities '(:work)))))
         (coordinator
           (make-orchestration-coordinator
            :id "tenant-coordinator" :agent-registry registry
            :tenant-id "tenant-a")))
    (coordinator-submit-task coordinator :id "tenant-task" :title "Tenant Task"
                             :metadata (list :tenant-id "tenant-b"))
    (signals agent-selection-denied
      (coordinator-dispatch-task coordinator "tenant-task" :agent-id :worker))))

(test rfc0011-coordination-run-api-and-recovery
  (let* ((log (make-session-log))
         (strategy (make-sequential-coordination-strategy))
         (task (list :id "run-task" :input "start"))
         (context
           (list :event-log log
                 :members (list (make-agent-group-member
                                 :agent-id :a :role :worker))
                 :executor
                 (lambda (agent task execution-context)
                   (declare (ignore task execution-context))
                   (list :output (list :agent agent))))))
    (let ((validated (validate-coordination-plan
                      strategy
                      (plan-coordination strategy task context)
                      context)))
      (is (getf validated :validated-p)))
    (signals invalid-coordination
      (validate-coordination-plan strategy (list :assignments nil) context))
    (let ((plan (list :assignments
                      (list (list :task-id "cap-task" :agent-id :a
                                  :task (list :id "cap-task"
                                              :required-capabilities '(:special)))))))
      (signals invalid-coordination
        (validate-coordination-plan strategy plan context))
      (let ((capable-context
              (list :members
                    (list (make-agent-group-member
                           :agent-id :a :role :worker
                           :allowed-capabilities '(:special))))))
        (is (getf (validate-coordination-plan strategy plan capable-context)
                  :validated-p))))
    (let* ((run (create-coordination-run
                 strategy (list :task task :context context
                                :run-id "run-api-1")))
           (executed (execute-coordination run)))
      (is (eq :completed (getf executed :status)))
      (is (equal "run-api-1" (getf executed :run-id)))
      (is (eq :completed (getf (coordination-status executed nil) :status)))
      (let ((suspended (suspend-coordination executed nil :reason "pause")))
        (is (eq :suspended (getf suspended :status)))
        (is (eq :suspended
                (getf (project-coordination-run log "run-api-1") :status))))
      (let ((resumed (resume-coordination executed nil :reason "resume")))
        (is (eq :running (getf resumed :status))))
      (let ((cancelled (cancel-coordination executed nil :reason "stop")))
        (is (eq :cancelled (getf cancelled :status)))
        (is (eq :cancelled
                (getf (project-coordination-run log "run-api-1") :status))))
      (let ((restored (restore-coordination-run log "run-api-1")))
        (is (eq :cancelled (getf restored :status)))))))

(test rfc0011-run-manager-execution-and-recovery
  (let* ((registry (ailh-agent-runtime:make-agent-registry))
         (descriptor (make-agent-descriptor
                      :id :runner :version "1.0.0"
                      :capabilities '(:work)))
         (definition (ailh-agent-runtime:make-agent-definition
                      :id :runner
                      :name "runner"
                      :version "1.0.0"
                      :capabilities '(:work))))
    (ailh-agent-runtime:register-agent-definition registry definition)
    (let* ((manager (ailh-agent-runtime:make-run-manager
                     :registry registry
                     :agent-loop (make-instance 'rfc0011-test-loop)))
           (run (create-orchestration-run
                 manager :runner "execute task"
                 :descriptor descriptor :task-id "run-task-1")))
      (is (not (null (ailh-agent-runtime:run-id run))))
      (let ((result (execute-orchestration-run manager run)))
        (is (eq :completed (ailh-agent-runtime:run-result-outcome result)))
        (is (equal '(:agent :runner)
                   (ailh-agent-runtime:run-result-value result))))
      (let* ((strategy (make-sequential-coordination-strategy))
             (context (list :members (list (make-agent-group-member
                                            :agent-id :runner :role :worker))
                            :run-manager manager
                            :agent-registry registry))
             (coordination
               (run-coordination-strategy
                strategy (list :id "run-task-2" :input "x") context)))
        (is (eq :completed (getf coordination :status)))
        (let ((agent-result (first (getf coordination :results))))
          (is (eq :completed (agent-result-status agent-result)))
          (is (not (null (agent-result-run-id agent-result))))
          (is (equal '(:agent :runner) (agent-result-output agent-result))))
        (is (>= (length (ailh-agent-runtime:run-manager-list-runs manager)) 2)))
      (let* ((coordinator
               (make-orchestration-coordinator
                :id "run-coordinator"
                :agent-registry (make-agent-descriptor-registry
                                 :descriptors (list descriptor))
                :run-manager manager)))
        (coordinator-submit-task coordinator :id "coord-task" :title "Coord Task")
        (let ((handoff (coordinator-dispatch-task coordinator "coord-task")))
          (is (not (null (handoff-run-id handoff))))
          (is (not (null (ailh-agent-runtime:run-manager-get-run
                          manager (handoff-run-id handoff))))))
        (coordinator-submit-task coordinator :id "execute-task"
                                 :title "Execute Task")
        (let ((executed (execute-task coordinator "execute-task")))
          (is (not (null (getf executed :run-result))))
          (is (eq :completed
                  (ailh-agent-runtime:run-result-outcome
                   (getf executed :run-result))))
          (is (eq :completed (task-status (get-task coordinator "execute-task"))))
          (is (not (null (handoff-run-id (getf executed :handoff))))))))))
