(in-package #:ailh-tests)

(in-suite :ailh-m35)

(test m35-agent-descriptors-hierarchical-budgets-and-deadlines
  ;; Agent descriptor validation, versioned registry, discovery, and data round-trip.
  (let* ((v1 (make-agent-descriptor
              :id :analyst :name "Analyst" :description "Market analyst"
              :version "1.0.0" :capabilities '(:research :market)
              :supported-tasks '(:investigate)
              :provider-id :fake :model "fake-model"
              :system-prompt "Analyze carefully." :tool-ids '(:read :grep)
              :max-turns 4 :metadata (list :team "research")))
         (v2 (make-agent-descriptor
              :id :analyst :name "Analyst" :description "Market analyst v2"
              :version "1.2.0" :capabilities '(:research :market :macro)
              :supported-tasks '(:investigate :summarize)
              :provider-id :fake :model "fake-model"))
         (registry (make-agent-descriptor-registry :descriptors (list v1 v2))))
    (is (eq :analyst (agent-descriptor-id v1)))
    (is (string= "1.0.0" (agent-descriptor-version v1)))
    (is (equal '(:research :market) (agent-descriptor-capabilities v1)))
    (is (equal '(:read :grep) (agent-descriptor-tool-ids v1)))
    (is (not (string= (agent-descriptor-content-hash v1)
                      (agent-descriptor-content-hash v2))))
    (is (agent-descriptor-valid-p v1))
    (is (eq v1 (register-agent-descriptor registry v1)))
    (is (eq v2 (find-agent-descriptor registry :analyst)))
    (is (eq v1 (find-agent-descriptor registry :analyst :version "1.0.0")))
    (is (equal '(:analyst) (agent-descriptor-registry-ids registry)))
    (is (= 2 (length (list-agent-descriptors registry :id :analyst))))
    (let ((discovered (discover-agent-descriptors
                       registry :capabilities '(:macro) :task-type :summarize)))
      (is (= 1 (length discovered)))
      (is (eq v2 (first discovered))))
    (is (null (discover-agent-descriptors registry :capabilities '(:macro)
                                          :task-type :unknown)))
    (let* ((data (agent-descriptor-data v1))
           (restored (agent-descriptor-from-data data)))
      (is (string= (agent-descriptor-content-hash v1)
                   (agent-descriptor-content-hash restored)))
      (is (equal (agent-descriptor-metadata v1)
                 (agent-descriptor-metadata restored)))
      (is (agent-descriptor-valid-p restored)))
    (signals invalid-agent-descriptor
      (make-agent-descriptor :id nil))
    (signals invalid-agent-descriptor
      (make-agent-descriptor :id :bad :capabilities (list 42)))
    (signals invalid-agent-descriptor
      (make-agent-descriptor :id :bad :max-turns 0))
    (signals invalid-agent-descriptor
      (make-agent-descriptor :id :bad :metadata (list :odd)))
    (signals duplicate-agent-descriptor
      (register-agent-descriptor
       registry (make-agent-descriptor :id :analyst :name "Other"
                                       :version "1.0.0")))
    (signals unknown-agent-descriptor
      (request-handoff registry :boss :missing "task"))
    (is (= 1 (length (unregister-agent-descriptor registry :analyst
                                                   :version "1.0.0"))))
    (is (eq v2 (find-agent-descriptor registry :analyst)))
    (is (= 1 (length (unregister-agent-descriptor registry :analyst))))
    (is (null (find-agent-descriptor registry :analyst)))
    (is (null (agent-descriptor-registry-ids registry))))
  ;; Hierarchical budgets aggregate child consumption and inherit the stricter deadline.
  (let* ((root (make-orchestration-budget
                :id :root :name "Root" :max-turns 3 :max-tokens 100
                :deadline 100 :now 0 :metadata (list :scope :run)))
         (child1 (budget-child root :id :child-1 :max-turns 2 :now 0))
         (child2 (budget-child root :id :child-2 :max-turns 5 :now 0)))
    (is (eq root (budget-parent child1)))
    (is (equal '(:child-1 :child-2)
               (mapcar #'budget-id (budget-children root))))
    (is (= 3 (budget-limit root :turns)))
    (is (= 2 (budget-limit child1 :turns)))
    (is (null (budget-limit child1 :tokens)))
    (is (= 2 (budget-remaining child1 :turns)))
    (is (= 100 (budget-remaining child2 :tokens)))
    (is (= 60 (budget-remaining child1 :deadline :now 40)))
    (is (= 100 (budget-deadline child1)))
    (is (not (budget-expired-p root :now 99)))
    (is (budget-expired-p root :now 100))
    (charge-budget child1 :turns :now 0)
    (is (= 1 (budget-used child1 :turns)))
    (is (= 1 (budget-used root :turns)))
    (is (= 1 (budget-remaining child1 :turns)))
    (charge-budget child1 :turns :amount 1 :now 0)
    (is (= 2 (budget-used child1 :turns)))
    (is (= 2 (budget-used root :turns)))
    (is (= 0 (budget-remaining child1 :turns)))
    (handler-case
        (progn (charge-budget child1 :turns :now 0)
               (fail "Expected child budget limit failure."))
      (orchestration-budget-exceeded (condition)
        (is (eq :turns (orchestration-budget-exceeded-resource condition)))
        (is (= 2 (orchestration-budget-exceeded-limit condition)))
        (is (= 2 (orchestration-budget-exceeded-used condition)))
        (is (= 1 (orchestration-budget-exceeded-requested condition)))))
    (is (budget-exceeded-p child1 :now 0))
    (is (not (budget-exceeded-p root :now 0)))
    (charge-budget child2 :turns :amount 1 :now 0)
    (is (= 3 (budget-used root :turns)))
    (is (= 0 (budget-remaining child2 :turns)))
    (handler-case
        (progn (charge-budget child2 :turns :now 0)
               (fail "Expected parent budget aggregate limit failure."))
      (orchestration-budget-exceeded (condition)
        (is (eq :turns (orchestration-budget-exceeded-resource condition)))
        (is (= 3 (orchestration-budget-exceeded-limit condition)))
        (is (= 3 (orchestration-budget-exceeded-used condition)))))
    (is (= 1 (budget-used child2 :turns)))
    (handler-case
        (progn (charge-budget root :tokens :amount 101 :now 0)
               (fail "Expected token limit failure."))
      (orchestration-budget-exceeded (condition)
        (is (eq :tokens (orchestration-budget-exceeded-resource condition)))
        (is (= 100 (orchestration-budget-exceeded-limit condition)))
        (is (= 0 (orchestration-budget-exceeded-used condition)))))
    (is (= 0 (budget-used root :tokens)))
    (signals orchestration-budget-exceeded
      (check-budget child1 :now 100))
    (let* ((snapshot (budget-data root))
           (children (getf snapshot :children)))
      (is (eq :root (getf snapshot :id)))
      (is (= 100 (getf snapshot :effective-deadline)))
      (is (= 3 (getf (getf snapshot :used) :turns)))
      (is (= 2 (length children)))
      (is (eq :child-2 (getf (second children) :id)))))
  (let ((timeout-budget (make-orchestration-budget
                         :id :timeout :timeout 5 :now 10)))
    (is (= 15 (budget-deadline timeout-budget)))
    (is (= 3 (budget-remaining timeout-budget :deadline :now 12)))
    (is (budget-expired-p timeout-budget :now 15))
    (signals invalid-coordinator
      (make-orchestration-budget :id :bad :max-turns -1))
    (signals invalid-coordinator
      (make-orchestration-budget :id :bad :timeout -1))))

(test m35-message-router-handoffs-and-delegation-depth
  (let* ((router (make-message-router :history-limit 2))
         (received '())
         (kind-received '())
         (worker-sub (message-router-subscribe
                      router :worker
                      (lambda (message)
                        (push (orchestration-message-id message) received)
                        :worker-ok)
                      :id :worker-sub))
         (kind-sub (message-router-subscribe
                    router '(:kind :task)
                    (lambda (message)
                      (push (orchestration-message-id message) kind-received)
                      :kind-ok)
                    :id :kind-sub))
         (error-sub (message-router-subscribe
                     router :all
                     (lambda (message)
                       (declare (ignore message))
                       (error "handler failure"))
                     :id :error-sub)))
    (is (eq :worker-sub (message-subscription-id worker-sub)))
    (is (= 3 (length (message-router-subscriptions router))))
    (let* ((message (make-orchestration-message
                     :id "m1" :sender :boss :recipient :worker
                     :kind :task :payload (list :task-id "t1")
                     :correlation-id "corr-1" :metadata (list :priority 5)))
           (deliveries (message-router-publish router message)))
      (is (= 3 (length deliveries)))
      (is (eq t (getf (first deliveries) :ok)))
      (is (eq :worker-ok (getf (first deliveries) :result)))
      (is (eq t (getf (second deliveries) :ok)))
      (is (eq :kind-ok (getf (second deliveries) :result)))
      (is (null (getf (third deliveries) :ok)))
      (is (search "handler failure" (getf (third deliveries) :error-text)))
      (is (equal '("m1") received))
      (is (equal '("m1") kind-received))
      (is (= 1 (length (message-router-history router))))
      (let ((routed (first (message-router-history router))))
        (is (= 1 (orchestration-message-sequence routed)))
        (is (not (null (orchestration-message-timestamp routed))))
        (is (equal '(:task-id "t1") (orchestration-message-payload routed)))
        (is (equal '(:priority 5) (orchestration-message-metadata routed)))))
    (message-router-publish
     router (make-orchestration-message :id "m2" :sender :boss :recipient :other
                                        :kind :event :payload "two"))
    (message-router-publish
     router (make-orchestration-message :id "m3" :sender :boss :recipient :other
                                        :kind :event :payload "three"))
    (is (= 2 (length (message-router-history router))))
    (is (equal '("m3" "m2")
               (mapcar #'orchestration-message-id
                       (reverse (message-router-history router)))))
    (is (eq :kind-sub (message-subscription-id kind-sub)))
    (is (eq error-sub (message-router-unsubscribe router :error-sub)))
    (signals unknown-message-subscription
      (message-router-unsubscribe router :error-sub))
    (signals invalid-orchestration-message
      (make-orchestration-message :id "" :sender :a :recipient :b :kind :task))
    (signals invalid-orchestration-message
      (make-orchestration-message :id "bad" :sender :a :recipient :b
                                  :kind :task :payload (list (make-hash-table))))
    (is (eq worker-sub (first (message-router-subscriptions router)))))
  ;; Delegation depth context and handoff transitions.
  (let* ((root (make-delegation-context :id :root :max-depth 2))
         (child (delegation-context-child root :id :child))
         (grandchild (delegation-context-child child :id :grandchild)))
    (is (= 0 (delegation-context-depth root)))
    (is (= 1 (delegation-context-depth child)))
    (is (= 2 (delegation-context-depth grandchild)))
    (is (eq :root (delegation-context-root-id grandchild)))
    (is (eq child (delegation-context-parent grandchild)))
    (is (delegation-context-can-delegate-p child))
    (is (not (delegation-context-can-delegate-p grandchild)))
    (is (= 3 (length (delegation-context-chain grandchild))))
    (is (equal '(:grandchild :child :root)
               (mapcar #'delegation-context-id
                       (delegation-context-chain grandchild))))
    (signals delegation-depth-exceeded
      (delegation-context-child grandchild :id :too-deep))
    (signals invalid-delegation-context
      (make-delegation-context :id :bad :max-depth -1))
    (let ((data (delegation-context-data grandchild)))
      (is (eq :grandchild (getf data :id)))
      (is (= 2 (getf data :depth)))))
  (let* ((registry (make-agent-descriptor-registry
                    :descriptors
                    (list (make-agent-descriptor
                           :id :worker :capabilities '(:market-data)))))
         (log (make-session-log))
         (router (make-message-router))
         (budget (make-orchestration-budget :id :handoff :max-turns 2))
         (root (make-delegation-context :id :root :max-depth 2))
         (handoff (request-handoff
                   registry :boss :worker "fetch AAPL"
                   :id "handoff-1"
                   :context (list :symbol "AAPL")
                   :artifacts (list "ticker:AAPL")
                   :budget budget
                   :delegation-context root
                   :required-capabilities '(:market-data)
                   :metadata (list :priority 1)
                   :target log
                   :message-router router)))
    (is (string= "handoff-1" (handoff-id handoff)))
    (is (eq :requested (handoff-status handoff)))
    (is (eq :boss (handoff-from-agent handoff)))
    (is (eq :worker (handoff-to-agent handoff)))
    (is (equal '(:symbol "AAPL") (handoff-context handoff)))
    (is (equal '("ticker:AAPL") (handoff-artifacts handoff)))
    (is (eq budget (handoff-budget handoff)))
    (is (= 1 (delegation-context-depth (handoff-delegation-context handoff))))
    (is (= 1 (length (project-handoffs log))))
    (is (eq :handoff (orchestration-message-kind
                      (first (message-router-history router)))))
    (signals invalid-handoff
      (request-handoff registry :boss :worker "fetch"
                       :required-capabilities '(:missing)))
    (accept-handoff handoff :target log)
    (is (eq :accepted (handoff-status handoff)))
    (complete-handoff handoff :result "quote-ok" :target log)
    (is (eq :completed (handoff-status handoff)))
    (is (string= "quote-ok" (handoff-result handoff)))
    (is (= 2 (length (handoff-history handoff))))
    (signals invalid-handoff-transition
      (accept-handoff handoff))
    (let* ((projected (project-handoffs log))
           (data (first projected)))
      (is (= 1 (length projected)))
      (is (eq :completed (getf data :status)))
      (is (string= "quote-ok" (getf data :result)))
      (is (= 1 (getf (getf data :delegation-context) :depth))))
    (let* ((second (request-handoff registry :boss :worker "second" :id "handoff-2"))
           (third (request-handoff registry :boss :worker "third" :id "handoff-3")))
      (is (eq :requested (handoff-status second)))
      (is (eq :requested (handoff-status third)))
      (reject-handoff second :reason "busy")
      (is (eq :rejected (handoff-status second)))
      (signals invalid-handoff-transition
        (accept-handoff second))
      (cancel-handoff third :reason "stop")
      (is (eq :cancelled (handoff-status third))))))

(test m35-schedulers-supervisors-and-coordinator
  ;; Priority task scheduling, graph execution, failure blocking, and cancellation.
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (scheduler (make-orchestration-scheduler :max-concurrent 1 :policy :priority)))
    (task-store-create store :id "a" :title "A" :metadata (list :priority 1))
    (task-store-create store :id "b" :title "B" :blocked-by '("a"))
    (task-store-create store :id "c" :title "C" :metadata (list :priority 10))
    (is (equal '("c" "a") (mapcar #'task-id (scheduler-plan scheduler store))))
    (let ((seen '()))
      (let ((summary
              (scheduler-run-wave
               scheduler store
               (lambda (task context)
                 (push (task-id task) seen)
                 (is (not (null (getf context :store))))
                 (format nil "done-~A" (task-id task))))))
        (is (= 1 (getf summary :scheduled)))
        (is (equal '("c") seen))
        (is (eq :completed (task-status (task-store-find store "c"))))
        (is (eq :pending (task-status (task-store-find store "a"))))
        (is (string= "done-c"
                     (getf (first (getf summary :results)) :result)))))
    (let ((summary
            (scheduler-run-task-graph
             scheduler store
             (lambda (task context)
               (declare (ignore context))
               (string-upcase (task-id task))))))
      (is (eq :completed (getf summary :status)))
      (is (= 2 (getf summary :waves)))
      (is (null (getf summary :remaining)))
      (is (eq :completed (task-status (task-store-find store "a"))))
      (is (eq :completed (task-status (task-store-find store "b")))))
    (is (not (null (scheduler-history scheduler)))))
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (scheduler (make-orchestration-scheduler)))
    (task-store-create store :id "x" :title "X")
    (task-store-create store :id "y" :title "Y" :blocked-by '("x"))
    (let ((summary
            (scheduler-run-task-graph
             scheduler store
             (lambda (task context)
               (declare (ignore context))
               (error "fail ~A" (task-id task))))))
      (is (eq :blocked (getf summary :status)))
      (is (equal '("x" "y") (getf summary :remaining)))
      (is (eq :blocked (task-status (task-store-find store "x"))))
      (is (eq :pending (task-status (task-store-find store "y"))))))
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (scheduler (make-orchestration-scheduler))
         (token (make-cancellation-token)))
    (task-store-create store :id "m" :title "M")
    (task-store-create store :id "n" :title "N")
    (cancel-cancellation-token token "stop")
    (let ((summary (scheduler-run-wave
                    scheduler store
                    (lambda (task context)
                      (declare (ignore task context))
                      "never")
                    :cancellation-token token)))
      (is (getf summary :cancelled-p))
      (is (eq :cancelled
              (getf (first (getf summary :results)) :status)))
      (is (eq :cancelled (task-status (task-store-find store "m"))))
      (is (eq :cancelled (task-status (task-store-find store "n"))))))
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (scheduler (make-orchestration-scheduler :max-concurrent 2)))
    (task-store-create store :id "p" :title "P")
    (task-store-create store :id "q" :title "Q")
    (task-store-create store :id "r" :title "R")
    (let ((summary (scheduler-run-wave
                    scheduler store
                    (lambda (task context)
                      (declare (ignore context))
                      (task-id task)))))
      (is (= 2 (getf summary :scheduled)))
      (is (equal '("p" "q")
                 (mapcar (lambda (item) (getf item :task-id))
                         (getf summary :results))))
      (is (= 1 (length (scheduler-plan scheduler store
                                       :limit 5)))))
    (signals invalid-orchestration-scheduler
      (make-orchestration-scheduler :max-concurrent 0))
    (signals invalid-orchestration-scheduler
      (make-orchestration-scheduler :policy :random)))
  ;; Supervisor depth, budgets, durable state, and cancellation propagation.
  (let* ((log (make-session-log))
         (registry (make-agent-descriptor-registry
                    :descriptors
                    (list (make-agent-descriptor :id :worker))))
         (budget (make-orchestration-budget :id :sup-budget :max-turns 10))
         (supervisor (make-supervisor :id "sup" :target log :registry registry
                                      :budget budget :max-depth 1))
         (c1 (supervisor-delegate supervisor "c1" :agent-id :worker
                                  :task "first" :metadata (list :order 1)))
         (c2 (supervisor-delegate supervisor "c2" :parent-id "c1"
                                  :task "second")))
    (is (equal '("c1" "c2")
               (mapcar #'supervisor-child-id (supervisor-children supervisor))))
    (is (= 0 (supervisor-child-depth c1)))
    (is (= 1 (supervisor-child-depth c2)))
    (is (equal "c1" (supervisor-child-parent-id c2)))
    (is (eq budget (budget-parent (supervisor-child-budget c1))))
    (is (eq (supervisor-child-budget c1)
            (budget-parent (supervisor-child-budget c2))))
    (signals delegation-depth-exceeded
      (supervisor-delegate supervisor "c3" :parent-id "c2" :task "too deep"))
    (signals duplicate-supervisor-child
      (supervisor-delegate supervisor "c1" :task "duplicate"))
    (signals unknown-supervisor-child
      (supervisor-delegate supervisor "c4" :parent-id "missing" :task "x"))
    (is (eq :pending (supervisor-child-status c1)))
    (supervisor-run-child supervisor "c2"
                          (lambda (context)
                            (is (= 1 (getf context :depth)))
                            (is (not (null (getf context :budget))))
                            (is (not (null (getf context :cancellation-token))))
                            (is (string= "second"
                                         (supervisor-child-task
                                          (getf context :child))))
                            :c2-result))
    (is (eq :completed (supervisor-child-status c2)))
    (is (eq :c2-result (supervisor-child-result c2)))
    (supervisor-run-child supervisor "c1"
                          (lambda (context)
                            (declare (ignore context))
                            (error "child failed")))
    (is (eq :failed (supervisor-child-status c1)))
    (is (search "child failed" (supervisor-child-condition-text c1)))
    (let ((c4 (supervisor-delegate supervisor "c4" :task "cancel me")))
      (is (eq :pending (supervisor-child-status c4)))
      (supervisor-cancel supervisor :reason "shutdown")
      (is (eq :cancelled (supervisor-child-status c4)))
      (is (cancellation-token-cancelled-p
           (supervisor-child-cancellation-token c4)))
      (is (cancellation-token-cancelled-p
           (supervisor-cancellation-token supervisor)))
      (is (eq :completed (supervisor-child-status c2)))
      (is (eq :failed (supervisor-child-status c1))))
    (let ((projected (project-supervisor-state log "sup")))
      (is (string= "sup" (getf projected :supervisor-id)))
      (is (eq :cancelled (getf projected :status)))
      (is (= 3 (length (getf projected :children))))
      (is (eq :completed
              (getf (find "c2" (getf projected :children)
                          :key (lambda (item) (getf item :id))
                          :test #'equal)
                    :status)))
      (is (eq :cancelled
              (getf (find "c4" (getf projected :children)
                          :key (lambda (item) (getf item :id))
                          :test #'equal)
                    :status)))
      (let ((restored (restore-supervisor log "sup" :registry registry
                                                        :budget budget
                                                        :max-depth 1)))
        (is (string= "sup" (supervisor-id restored)))
        (is (= 3 (length (supervisor-children restored))))
        (is (eq :completed
                (supervisor-child-status (supervisor-find-child restored "c2"))))
        (is (eq :c2-result
                (supervisor-child-result
                 (supervisor-find-child restored "c2"))))
        (is (cancellation-token-cancelled-p
             (supervisor-cancellation-token restored)))))
    (is (eq :failed (supervisor-child-status c1)))
    (signals invalid-supervisor
      (make-supervisor :id "bad" :max-depth -1))
    (signals invalid-supervisor
      (make-supervisor :id "bad" :target log :log log)))
  ;; Coordinator task graph, handoff dispatch, and cancellation propagation.
  (let* ((log (make-session-log))
         (registry (make-agent-descriptor-registry
                    :descriptors
                    (list (make-agent-descriptor
                           :id :analyst :capabilities '(:analysis)
                           :supported-tasks '(:investigate)))))
         (budget (make-orchestration-budget :id :coord-budget :max-turns 5))
         (coordinator (make-orchestration-coordinator
                       :id "coord" :log log :agent-registry registry
                       :budget budget :max-depth 1)))
    (coordinator-submit-task coordinator :id "t1" :title "Investigate"
                             :metadata (list :task-type :investigate
                                             :priority 5))
    (coordinator-submit-task coordinator :id "t2" :title "Follow-up"
                             :blocked-by '("t1"))
    (let* ((handoff (coordinator-dispatch-task coordinator "t1"))
           (budget-child (handoff-budget handoff)))
      (is (eq :requested (handoff-status handoff)))
      (is (eq :analyst (handoff-to-agent handoff)))
      (is (string= "t1" (getf (handoff-context handoff) :task-id)))
      (is (not (null budget-child)))
      (is (eq budget (budget-parent budget-child)))
      (is (= 1 (length (coordinator-handoffs coordinator))))
      (accept-handoff handoff)
      (complete-handoff handoff :result "done")
      (is (eq :completed (handoff-status handoff))))
    (let ((seen '()))
      (let ((summary
              (coordinator-run-ready-tasks
               coordinator
               (lambda (task context)
                 (push (task-id task) seen)
                 (is (not (null (getf context :budget))))
                 (is (eq budget (budget-parent (getf context :budget))))
                 (format nil "ran-~A" (task-id task))))))
        (is (= 1 (getf summary :scheduled)))
        (is (equal '("t1") seen)))
      (let ((summary
              (coordinator-run-task-graph
               coordinator
               (lambda (task context)
                 (declare (ignore context))
                 (format nil "ran-~A" (task-id task))))))
        (is (eq :completed (getf summary :status)))
        (is (= 1 (getf summary :waves)))))
    (is (eq :completed (task-status (task-store-find
                                    (coordinator-task-store coordinator) "t2"))))
    (coordinator-submit-task coordinator :id "p" :title "Parent")
    (coordinator-submit-task coordinator :id "q" :title "Child" :blocked-by '("p"))
    (let* ((handoff (coordinator-dispatch-task coordinator "q"))
           (cancelled (coordinator-cancel-task coordinator "p" :reason "halt")))
      (is (equal '("p" "q") cancelled))
      (is (eq :cancelled (task-status (task-store-find
                                      (coordinator-task-store coordinator) "p"))))
      (is (eq :cancelled (task-status (task-store-find
                                      (coordinator-task-store coordinator) "q"))))
      (is (eq :cancelled (handoff-status handoff))))
    (let* ((child (supervisor-delegate (coordinator-supervisor coordinator)
                                       "coord-child" :task "child"))
           (result (coordinator-cancel coordinator :reason "stop all")))
      (is (eq :cancelled (getf result :status)))
      (is (eq :cancelled (supervisor-child-status child)))
      (is (cancellation-token-cancelled-p
           (coordinator-cancellation-token coordinator))))
    (let ((report (coordinator-report coordinator)))
      (is (string= "coord" (getf report :id)))
      (is (equal '(:analyst) (getf report :agent-ids)))
      (is (not (null (getf report :supervisor))))
      (is (not (null (getf report :budget)))))
    (signals unknown-task
      (coordinator-dispatch-task coordinator "missing"))
    (signals unknown-agent-descriptor
      (progn
        (coordinator-submit-task coordinator :id "t3" :title "No agent"
                                 :metadata (list :task-type :unknown))
        (coordinator-dispatch-task coordinator "t3")))))

(test m35-workflow-version-dag-branch-retry-timeout-and-compensation
  ;; Activity validation, cycles, versioned registry, and content pinning.
  (signals invalid-workflow
    (make-workflow-version :id :bad :activities nil))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :timer))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :signal))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :handler))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :agent :prompt 42))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :handler :handler #'identity
                            :max-attempts 0))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :handler :handler #'identity
                            :timeout 0))
  (signals invalid-workflow-activity
    (make-workflow-activity :id :a :kind :handler :handler #'identity
                            :retry-delay -1))
  (signals invalid-workflow
    (make-workflow-version :id :bad :parallel-p t :max-parallel 0
                           :activities (list (make-workflow-activity
                                              :id :a :kind :handler
                                              :handler #'identity))))
  (signals duplicate-workflow-step
    (make-workflow-version
     :id :bad
     :activities (list (make-workflow-activity :id :a :kind :handler :handler #'identity)
                       (make-workflow-activity :id :a :kind :handler :handler #'identity))))
  (signals invalid-workflow
    (make-workflow-version
     :id :bad
     :activities (list (make-workflow-activity :id :a :kind :handler :handler #'identity
                                               :depends-on '(:missing)))))
  (signals workflow-activity-cycle
    (make-workflow-version
     :id :cyclic
     :activities (list (make-workflow-activity :id :a :kind :handler :handler #'identity
                                               :depends-on '(:b))
                       (make-workflow-activity :id :b :kind :handler :handler #'identity
                                               :depends-on '(:a)))))
  (let* ((left (make-workflow-activity :id :left :kind :handler :handler #'identity))
         (v1 (make-workflow-version :id :graph :version "1.0.0"
                                    :activities (list left)))
         (v1b (make-workflow-version :id :graph :version "1.0.0"
                                     :activities (list left)))
         (v2 (make-workflow-version :id :graph :version "1.1.0"
                                    :description "Second version"
                                    :activities (list left)))
         (registry (make-workflow-version-registry)))
    (is (workflow-version-valid-p v1))
    (is (string= (workflow-version-content-hash v1)
                 (workflow-version-content-hash v1b)))
    (is (not (string= (workflow-version-content-hash v1)
                      (workflow-version-content-hash v2))))
    (is (eq v1 (workflow-version-register registry v1)))
    (is (eq v1 (workflow-version-register registry v1b)))
    (workflow-version-register registry v2)
    (is (eq v2 (workflow-version-find registry :graph)))
    (is (eq v1 (workflow-version-find registry :graph :version "1.0.0")))
    (is (equal '("1.0.0" "1.1.0")
               (workflow-version-registry-versions registry :graph)))
    (is (equal '(:graph) (workflow-version-registry-ids registry)))
    (signals duplicate-workflow-version
      (workflow-version-register
       registry (make-workflow-version :id :graph :version "1.1.0"
                                       :description "conflict"
                                       :activities (list left))))
    (let ((pin (workflow-version-pin v1)))
      (is (eq :graph (getf pin :workflow-id)))
      (is (string= "1.0.0" (getf pin :version)))
      (is (string= (workflow-version-content-hash v1)
                   (getf pin :content-hash))))
    (let* ((data (workflow-version-data v1))
           (restored (workflow-version-from-data data)))
      (is (string= (workflow-version-content-hash v1)
                   (workflow-version-content-hash restored)))
      (is (workflow-version-valid-p restored)))
    (let* ((data (copy-tree (workflow-version-data v1))))
      (setf (getf data :description) "tampered")
      (signals workflow-version-mismatch
        (workflow-version-from-data data)))
    (is (= 2 (length (workflow-version-registry-remove registry :graph))))
    (is (null (workflow-version-find registry :graph))))
  ;; DAG branching, skipped branch propagation, output parser, and projection.
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :dag :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :root :kind :handler
              :handler (lambda (context)
                         (declare (ignore context))
                         "root"))
             (make-workflow-activity
              :id :left :kind :handler :depends-on '(:root)
              :output-parser (lambda (activity output)
                               (declare (ignore activity))
                               (list :value output))
              :handler (lambda (context)
                         (format nil "L-~A" (getf context :previous))))
             (make-workflow-activity
              :id :skip :kind :handler :depends-on '(:root)
              :condition (lambda (context)
                           (declare (ignore context))
                           nil)
              :handler (lambda (context)
                         (declare (ignore context))
                         "never"))
             (make-workflow-activity
              :id :join :kind :handler :depends-on '(:left :skip)
              :run-after-skip-p t
              :handler (lambda (context)
                         (format nil "J-~A" (getf context :previous)))))))
         (result (run-workflow-version
                  workflow :input "input" :event-log log :run-id "dag-run" :security-manager (default-security-manager))))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (eq :dag (workflow-version-run-result-workflow-id result)))
    (is (string= "1.0.0" (workflow-version-run-result-version result)))
    (is (string= (workflow-version-content-hash workflow)
                 (workflow-version-run-result-definition-hash result)))
    (is (string= "J-L-root" (workflow-version-run-result-final-output result)))
    (is (equal '((:root . "root") (:left . "L-root") (:join . "J-L-root"))
               (workflow-version-run-result-outputs result)))
    (is (equal '((:left :value "L-root"))
               (workflow-version-run-result-structured-outputs result)))
    (let ((results (workflow-version-run-result-activity-results result)))
      (is (equal '(:root :left :skip :join)
                 (mapcar #'workflow-activity-result-activity-id results)))
      (is (eq :completed (workflow-activity-result-status (first results))))
      (is (eq :skipped (workflow-activity-result-status (third results))))
      (is (eq :completed (workflow-activity-result-status (fourth results))))
      (is (string= "J-L-root"
                   (workflow-activity-result-output (fourth results))))
      (is (= 1 (workflow-activity-result-attempts (second results)))))
    (let ((projected (project-workflow-version-run log "dag-run")))
      (is (eq :completed (getf projected :status)))
      (is (string= "J-L-root" (getf projected :final-output)))
      (is (= 4 (length (getf projected :activity-results))))
      (is (equal '((:root . "root") (:left . "L-root") (:join . "J-L-root"))
                 (getf projected :outputs))))
    (is (equal (project-workflow-version-run log "dag-run")
               (project-workflow-version-run
                (decode-session-log (encode-session-log log)) "dag-run"))))
  ;; Retry attempts, retry predicate suppression, and retry events.
  (let* ((log (make-session-log))
         (counter 0)
         (workflow
           (make-workflow-version
            :id :retry :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :flaky :kind :handler :max-attempts 3
              :handler (lambda (context)
                         (declare (ignore context))
                         (incf counter)
                         (if (< counter 3)
                             (error "temporary ~D" counter)
                             "recovered"))))))
         (result (run-workflow-version workflow :event-log log :run-id "retry-run" :security-manager (default-security-manager))))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (string= "recovered" (workflow-version-run-result-final-output result)))
    (is (= 3 counter))
    (is (= 3 (workflow-activity-result-attempts
              (first (workflow-version-run-result-activity-results result)))))
    (let ((events (ailh-workflow::workflow-version-extension-events log :run-id "retry-run")))
      (is (= 2 (count :activity-retry events
                      :key (lambda (event)
                             (getf (extension-event-data event) :action)))))))
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :no-retry :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :fail :kind :handler :max-attempts 3
              :retry-if (lambda (condition)
                          (declare (ignore condition))
                          nil)
              :handler (lambda (context)
                         (declare (ignore context))
                         (error "permanent"))))))
         (result (run-workflow-version workflow :event-log log :run-id "nr-run" :security-manager (default-security-manager))))
    (is (eq :failed (workflow-version-run-result-stop-reason result)))
    (is (= 1 (workflow-activity-result-attempts
              (first (workflow-version-run-result-activity-results result))))))
  ;; Timeout, reverse compensation ordering, and budget-exceeded compensation.
  (let* ((log (make-session-log))
         (compensated '())
         (workflow
           (make-workflow-version
            :id :timeout :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :first :kind :handler
              :compensation (lambda (context)
                              (declare (ignore context))
                              (push :first compensated)
                              "undone")
              :handler (lambda (context)
                         (declare (ignore context))
                         "first"))
             (make-workflow-activity
              :id :slow :kind :handler :depends-on '(:first)
              :timeout 0.02
              :handler (lambda (context)
                         (declare (ignore context))
                         (platform-sleep 0.2)
                         "late")))))
         (result (run-workflow-version workflow :event-log log :run-id "timeout-run" :security-manager (default-security-manager))))
    (is (eq :failed (workflow-version-run-result-stop-reason result)))
    (is (equal '(:first) compensated))
    (is (= 1 (length (workflow-version-run-result-compensation-results result))))
    (is (eq :first (getf (first (workflow-version-run-result-compensation-results
                                      result))
                                :activity-id)))
    (is (eq :failed (workflow-activity-result-status
                     (second (workflow-version-run-result-activity-results result))))))
  (let* ((compensated '())
         (workflow
           (make-workflow-version
            :id :compensate :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :a :kind :handler
              :compensation (lambda (context)
                              (declare (ignore context))
                              (push :a compensated))
              :handler (lambda (context) (declare (ignore context)) "a"))
             (make-workflow-activity
              :id :b :kind :handler :depends-on '(:a)
              :compensation (lambda (context)
                              (declare (ignore context))
                              (push :b compensated))
              :handler (lambda (context) (declare (ignore context)) "b"))
             (make-workflow-activity
              :id :c :kind :handler :depends-on '(:b)
              :handler (lambda (context)
                         (declare (ignore context))
                         (error "c failed"))))))
         (result (run-workflow-version workflow :run-id "comp-run" :security-manager (default-security-manager))))
    (is (eq :failed (workflow-version-run-result-stop-reason result)))
    (is (equal '(:a :b) compensated))
    (is (equal '(:b :a)
               (mapcar (lambda (item) (getf item :activity-id))
                       (workflow-version-run-result-compensation-results result)))))
  (let* ((log (make-session-log))
         (compensated '())
         (budget (make-orchestration-budget :id :wf-budget :max-tokens 100))
         (workflow
           (make-workflow-version
            :id :budgeted :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :a :kind :handler
              :compensation (lambda (context)
                              (declare (ignore context))
                              (push :a compensated))
              :handler (lambda (context) (declare (ignore context)) "a"))
             (make-workflow-activity
              :id :b :kind :handler :depends-on '(:a)
              :handler (lambda (context)
                         (charge-budget (getf context :budget) :tokens :amount 100)
                         (charge-budget (getf context :budget) :tokens :amount 1)
                         "never")))))
         (result (run-workflow-version workflow :event-log log
                                        :run-id "budget-run" :budget budget :security-manager (default-security-manager))))
    (is (eq :budget-exceeded (workflow-version-run-result-stop-reason result)))
    (is (equal '(:a) compensated))
    (is (= 100 (budget-used budget :tokens))))
  ;; Parallel ready activity execution with deterministic result ordering.
  (let* ((lock (make-lock :name "m35-parallel"))
         (active 0)
         (max-active 0)
         (worker
           (lambda (label)
             (lambda (context)
               (declare (ignore context))
               (with-lock (lock)
                 (incf active)
                 (setf max-active (max max-active active)))
               (platform-sleep 0.05)
               (with-lock (lock)
                 (decf active))
               label)))
         (workflow
           (make-workflow-version
            :id :parallel :version "1.0.0" :parallel-p t :max-parallel 2
            :activities
            (list
             (make-workflow-activity :id :p :kind :handler :handler (funcall worker "p"))
             (make-workflow-activity :id :q :kind :handler :handler (funcall worker "q")))))
         (result (run-workflow-version workflow :run-id "parallel-run" :security-manager (default-security-manager))))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (equal '(:p :q)
               (mapcar #'workflow-activity-result-activity-id
                       (workflow-version-run-result-activity-results result))))
    (when (platform-threading-supported-p)
      (is (>= max-active 2))))
  ;; Cancellation during a handler triggers compensation of completed work.
  (let* ((log (make-session-log))
         (compensated '())
         (workflow
           (make-workflow-version
            :id :cancel :version "1.0.0"
            :activities
            (list
             (make-workflow-activity
              :id :a :kind :handler
              :compensation (lambda (context)
                              (declare (ignore context))
                              (push :a compensated))
              :handler (lambda (context) (declare (ignore context)) "a"))
             (make-workflow-activity
              :id :b :kind :handler :depends-on '(:a)
              :handler (lambda (context)
                         (declare (ignore context))
                         (error 'agent-cancelled :reason "stop"))))))
         (result (run-workflow-version workflow :event-log log :run-id "cancel-run" :security-manager (default-security-manager))))
    (is (eq :cancelled (workflow-version-run-result-stop-reason result)))
    (is (equal '(:a) compensated))
    (is (eq :cancelled (workflow-activity-result-status
                        (second (workflow-version-run-result-activity-results result)))))))

(test m35-workflow-version-durable-waits-approvals-signals-timers-and-pinning
  ;; Timer waiting/resume semantics.
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :timer-flow :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :wait :kind :timer :due-at 100 :output "tick"))))
         (waiting (run-workflow-version workflow :event-log log :run-id "timer-run"
                                        :now 90 :security-manager (default-security-manager))))
    (is (eq :waiting (workflow-version-run-result-stop-reason waiting)))
    (is (eq :timer (workflow-version-run-result-waiting-kind waiting)))
    (is (= 100 (workflow-version-run-result-resume-at waiting)))
    (is (eq :waiting (workflow-activity-result-status
                      (first (workflow-version-run-result-activity-results waiting)))))
    (let ((state (project-workflow-version-run log "timer-run")))
      (is (eq :waiting (getf state :status)))
      (is (eq :timer (getf state :waiting-kind)))
      (is (= 100 (getf state :resume-at))))
    (let ((still (resume-workflow-version workflow :run-id "timer-run"
                                           :event-log log :now 99 :security-manager (default-security-manager))))
      (is (eq :waiting (workflow-version-run-result-stop-reason still))))
    (let ((done (resume-workflow-version workflow :run-id "timer-run"
                                          :event-log log :now 100 :security-manager (default-security-manager))))
      (is (eq :completed (workflow-version-run-result-stop-reason done)))
      (is (string= "tick" (workflow-version-run-result-final-output done)))
      (is (eq :completed
              (getf (project-workflow-version-run log "timer-run") :status)))))
  ;; Signal waiting and durable delivery.
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :signal-flow :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :wait :kind :signal :signal-id :go))))
         (waiting (run-workflow-version workflow :event-log log :run-id "signal-run" :security-manager (default-security-manager))))
    (is (eq :waiting (workflow-version-run-result-stop-reason waiting)))
    (is (eq :signal (workflow-version-run-result-waiting-kind waiting)))
    (is (eq :go (workflow-version-run-result-waiting-for waiting)))
    (is (null (ailh-workflow::workflow-version-signal-payload log "signal-run" :go)))
    (workflow-version-signal log "signal-run" :go "payload-1")
    (is (string= "payload-1"
                 (ailh-workflow::workflow-version-signal-payload log "signal-run" :go)))
    (let ((done (resume-workflow-version workflow :run-id "signal-run"
                                          :event-log log :security-manager (default-security-manager))))
      (is (eq :completed (workflow-version-run-result-stop-reason done)))
      (is (string= "payload-1"
                   (workflow-version-run-result-final-output done))))
    (signals invalid-workflow-execution
      (workflow-version-signal log "signal-run" nil "bad"))
    (signals invalid-workflow-execution
      (workflow-version-signal log "signal-run" :go (make-hash-table))))
  ;; Durable approval waiting, approve, deny, and immediate hook decisions.
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :approval-flow :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (waiting (run-workflow-version workflow :event-log log
                                        :run-id "approval-run" :security-manager (default-security-manager))))
    (is (eq :waiting (workflow-version-run-result-stop-reason waiting)))
    (is (eq :approval (workflow-version-run-result-waiting-kind waiting)))
    (is (eq :release (workflow-version-run-result-waiting-for waiting)))
    (is (null (workflow-version-approval-decision log "approval-run" :release)))
    (workflow-version-decide log "approval-run" :release t :reason "ship it")
    (let ((decision (workflow-version-approval-decision
                     log "approval-run" :release)))
      (is (eq t (getf decision :approved-p)))
      (is (string= "ship it" (getf decision :reason))))
    (let ((done (resume-workflow-version workflow :run-id "approval-run"
                                          :event-log log :security-manager (default-security-manager))))
      (is (eq :completed (workflow-version-run-result-stop-reason done)))
      (is (string= "ship it" (workflow-version-run-result-final-output done)))
      (let ((state (project-workflow-version-run log "approval-run")))
        (is (eq :completed (getf state :status)))
        (is (equal (project-workflow-version-run log "approval-run")
                   (project-workflow-version-run
                    (decode-session-log (encode-session-log log))
                    "approval-run")))))
    (signals invalid-workflow-execution
      (resume-workflow-version workflow :run-id "approval-run" :event-log log :security-manager (default-security-manager))))
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :approval-denied :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (waiting (run-workflow-version workflow :event-log log
                                        :run-id "deny-run" :security-manager (default-security-manager))))
    (declare (ignore waiting))
    (workflow-version-decide log "deny-run" :release nil :reason "no go")
    (let ((result (resume-workflow-version workflow :run-id "deny-run"
                                           :event-log log :security-manager (default-security-manager))))
      (is (eq :approval-denied (workflow-version-run-result-stop-reason result)))
      (is (eq :denied (workflow-activity-result-status
                       (first (workflow-version-run-result-activity-results result)))))
      (is (eq :approval-denied
              (getf (project-workflow-version-run log "deny-run") :status)))))
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :approval-hook :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (result (run-workflow-version
                  workflow :event-log log :run-id "hook-run"
                  :approval-hook (lambda (info)
                                   (is (eq :approval-hook (getf info :workflow-id)))
                                   (values t "hook ok")) :security-manager (default-security-manager))))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (string= "hook ok" (workflow-version-run-result-final-output result)))
    (let ((decision (workflow-version-approval-decision log "hook-run" :release)))
      (is (eq t (getf decision :approved-p)))
      (is (string= "hook ok" (getf decision :reason)))))
  ;; Immutable version/hash pin mismatch on resume.
  (let* ((log (make-session-log))
         (activity (make-workflow-activity :id :wait :kind :signal :signal-id :go))
         (v1 (make-workflow-version :id :pin :version "1.0.0"
                                    :activities (list activity)))
         (v2 (make-workflow-version :id :pin :version "1.1.0"
                                    :description "changed"
                                    :activities (list activity)))
         (v1b (make-workflow-version :id :pin :version "1.0.0"
                                     :description "changed same version"
                                     :activities (list activity))))
    (run-workflow-version v1 :event-log log :run-id "pin-run" :security-manager (default-security-manager))
    (signals workflow-version-mismatch
      (resume-workflow-version v2 :run-id "pin-run" :event-log log :security-manager (default-security-manager)))
    (signals workflow-version-mismatch
      (resume-workflow-version v1b :run-id "pin-run" :event-log log :security-manager (default-security-manager)))
    (workflow-version-signal log "pin-run" :go "ok")
    (is (eq :completed
            (workflow-version-run-result-stop-reason
             (resume-workflow-version v1 :run-id "pin-run" :event-log log :security-manager (default-security-manager))))))
  (signals invalid-workflow-execution
    (resume-workflow-version
     (make-workflow-version
      :id :missing :version "1.0.0"
      :activities (list (make-workflow-activity
                         :id :a :kind :handler :handler #'identity)))
     :run-id "missing-run" :event-log (make-session-log) :security-manager (default-security-manager))))

(test rfc0003-task-lifecycle-state-machine-results-and-scheduler
  ;; Full RFC task lifecycle with input, assignment, waits, blocks, result,
  ;; projection round-trip, and terminal-state enforcement.
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (input (list :symbol "AAPL" :depth 2))
         (budget (list :turns 4 :tokens 1000))
         (created (task-store-create store
                                     :id "life" :title "Lifecycle"
                                     :status :created
                                     :input input
                                     :parent-task-id "parent"
                                     :budget budget
                                     :deadline 99.5
                                     :metadata '(:priority 2))))
    (is (eq :created (task-status created)))
    (is (equal input (task-input created)))
    (is (string= "parent" (task-parent-task-id created)))
    (is (equal budget (task-budget created)))
    (is (= 99.5 (task-deadline created)))
    (is (realp (task-created-at created)))
    (is (not (task-terminal-status-p :created)))
    (is (task-terminal-status-p :completed))
    (is (task-terminal-status-p :failed))
    (is (task-terminal-status-p :cancelled))
    (is (valid-task-transition-p :created :queued))
    (is (valid-task-transition-p created :queued :assigned))
    (is (not (valid-task-transition-p :created :running)))
    (is (not (valid-task-transition-p :queued :running)))
    (is (not (valid-task-transition-p :completed :running)))
    (let ((queued (task-store-queue store "life" :reason "admit")))
      (is (eq :queued (task-status queued)))
      (let ((assigned (task-store-assign store "life" :agent-id :analyst)))
        (is (eq :assigned (task-status assigned)))
        (is (eq :analyst (task-assigned-agent-id assigned)))
        (let ((running (task-store-start store "life")))
          (is (eq :running (task-status running)))
          (let ((waiting (task-store-wait store "life" :reason "approval")))
            (is (eq :waiting (task-status waiting)))
            (signals invalid-task-transition
              (task-store-update store "life"
                                 :expected-revision (task-revision waiting)
                                 :status :completed
                                 :result (make-task-result
                                          :task-id "life" :content "too early")))
            (let ((blocked (task-store-block store "life" :reason "dependency")))
              (is (eq :blocked (task-status blocked)))
              (let ((requeued (task-store-requeue store "life")))
                (is (eq :queued (task-status requeued)))
                (task-store-assign store "life" :agent-id :analyst)
                (task-store-start store "life")
                (let ((paused (task-store-pause store "life" :reason "user")))
                  (is (eq :paused (task-status paused)))
                  (is (eq :running (task-status (task-store-resume store "life"))))
                  (let* ((current (task-store-find store "life"))
                         (result (make-task-result
                                  :task-id "life"
                                  :status :completed
                                  :content (list :answer 42)
                                  :artifacts (list "report.txt")
                                  :metadata (list :source :test))))
                    (signals invalid-task
                      (task-store-update store "life"
                                         :expected-revision (task-revision current)
                                         :status :completed))
                    (let ((completed (task-store-complete store "life" result
                                                          :reason "done")))
                      (is (eq :completed (task-status completed)))
                      (is (eq :completed (task-result-status (task-result-of completed))))
                      (is (equal (list :answer 42)
                                 (task-result-content (task-result-of completed))))
                      (is (equal (list "report.txt")
                                 (task-result-artifacts (task-result-of completed))))
                      (is (equal (list :source :test)
                                 (task-result-metadata (task-result-of completed))))
                      (is (not (valid-task-transition-p completed :completed :running)))
                      (signals invalid-task-transition
                        (task-store-update store "life"
                                           :expected-revision (task-revision completed)
                                           :status :running))
                      (let* ((plist (task-record-to-plist completed))
                             (reloaded (task-record-from-plist plist))
                             (projection (task-projection log)))
                        (is (equal plist (task-record-to-plist reloaded)))
                        (is (equal plist (first projection))))
                      (let ((task-events
                              (remove-if-not
                               (lambda (event)
                                 (and (typep event 'extension-event)
                                      (eq (extension-event-kind event) :task)))
                               (session-log-events log))))
                        (is (some (lambda (event)
                                    (eq :waiting
                                        (getf (extension-event-data event)
                                              :previous-status)))
                                  task-events)))))))))))))
  ;; Failure requires structured error; cancellation auto-queues created tasks.
  (let* ((log (make-session-log))
         (store (make-task-store :log log)))
    (task-store-create store :id "fail" :title "Fail" :status :created)
    (task-store-queue store "fail")
    (task-store-assign store "fail" :agent-id "worker")
    (task-store-start store "fail")
    (let ((running (task-store-find store "fail")))
      (signals invalid-task
        (task-store-update store "fail"
                           :expected-revision (task-revision running)
                           :status :failed)))
    (let ((failed (task-store-fail store "fail"
                                   (list :type :timeout :message "timed out"))))
      (is (eq :failed (task-status failed)))
      (is (equal (list :type :timeout :message "timed out")
                 (task-error failed)))
      (signals invalid-task-transition
        (task-store-update store "fail"
                           :expected-revision (task-revision failed)
                           :status :queued)))
    (task-store-create store :id "cancel-created" :title "Cancel"
                       :status :created)
    (let ((cancelled (task-store-cancel store "cancel-created"
                                        :reason "no longer needed")))
      (is (eq :cancelled (task-status cancelled))))
    (signals invalid-task
      (make-task-result :task-id "t" :status :running :content "bad"))
    (signals invalid-task
      (make-task-result :task-id "" :content "bad"))
    (signals invalid-task
      (task-result-from-plist '(:task-id "t" :status :bogus))))
  ;; Scheduler drives RFC tasks through running/completed and running/failed.
  (let* ((log (make-session-log))
         (store (make-task-store :log log))
         (scheduler (make-orchestration-scheduler)))
    (task-store-create store :id "rfc-ok" :title "RFC OK" :status :created)
    (let ((summary (scheduler-run-wave
                    scheduler store
                    (lambda (task context)
                      (is (eq :running (task-status task)))
                      (is (not (null (getf context :task-id))))
                      (list :processed (task-id task))))))
      (is (eq :completed (getf (first (getf summary :results)) :status)))
      (let ((task (task-store-find store "rfc-ok")))
        (is (eq :completed (task-status task)))
        (is (typep (task-result-of task) 'task-result))
        (is (equal (list :processed "rfc-ok")
                   (task-result-content (task-result-of task))))))
    (task-store-create store :id "rfc-bad" :title "RFC Bad" :status :created)
    (let ((summary (scheduler-run-wave
                    scheduler store
                    (lambda (task context)
                      (declare (ignore task context))
                      (error "rfc boom")))))
      (is (eq :failed (getf (first (getf summary :results)) :status)))
      (let ((task (task-store-find store "rfc-bad")))
        (is (eq :failed (task-status task)))
        (is (equal :task-execution-failed
                   (getf (task-error task) :type)))
        (is (search "rfc boom" (getf (task-error task) :message)))))))

(test rfc0005-agent-groups-membership-lifecycle-and-registry
  (let* ((log (make-session-log))
         (descriptor (make-agent-descriptor
                      :id :analyst :version "1.0.0"
                      :capabilities '(:research :market)))
         (lead (make-agent-group-member
                :agent-id :lead :role :coordinator
                :allowed-capabilities '(:research)
                :communication-policy '(:mode :group)
                :task-assignment-policy '(:max-tasks 2)
                :metadata '(:seniority 10)))
         (group (make-agent-group
                 :id :team :name "Research Team" :type :dynamic
                 :members (list lead descriptor)
                 :coordinator :lead :strategy :sequential
                 :policy '(:access :group) :metadata '(:team "alpha")
                 :log log)))
    (is (eq :team (agent-group-id group)))
    (is (string= "Research Team" (agent-group-name group)))
    (is (eq :dynamic (agent-group-type group)))
    (is (eq :created (agent-group-state group)))
    (is (not (agent-group-active-p group)))
    (is (not (agent-group-stopped-p group)))
    (is (not (agent-group-disposed-p group)))
    (is (= 2 (length (agent-group-members group))))
    (is (equal '(:lead :analyst) (agent-group-member-ids group)))
    (is (eq :lead (agent-group-coordinator group)))
    (is (equal '(:research) (agent-group-member-allowed-capabilities lead)))
    (is (equal '(:mode :group) (agent-group-member-communication-policy lead)))
    (is (equal '(:max-tasks 2) (agent-group-member-task-assignment-policy lead)))
    (is (equal '(:seniority 10) (agent-group-member-metadata lead)))
    (let* ((analyst-member (find-agent-group-member group :analyst))
           (plist (agent-group-member-to-plist analyst-member))
           (restored (agent-group-member-from-plist plist)))
      (is (typep analyst-member 'agent-group-member))
      (is (eq :worker (agent-group-member-role analyst-member)))
      (is (equal '(:research :market)
                 (agent-group-member-allowed-capabilities analyst-member)))
      (is (equal plist (agent-group-member-to-plist restored))))
    (is (typep (agent-group-strategy group) 'coordination-strategy))
    (is (eq :sequential (coordination-strategy-kind (agent-group-strategy group))))
    (is (eq :sequential (coordination-strategy-name (agent-group-strategy group))))
    (is (equal '(:access :group) (agent-group-policy group)))
    (is (equal '(:team "alpha") (agent-group-metadata group)))
    (is (valid-agent-group-transition-p :created :initialized))
    (is (valid-agent-group-transition-p :created :initialized :active))
    (is (not (valid-agent-group-transition-p :created :active)))
    (is (valid-agent-group-transition-p :active :draining))
    (is (valid-agent-group-transition-p :draining :stopped))
    (is (not (valid-agent-group-transition-p :disposed :active)))
    (signals invalid-agent-group
      (make-agent-group :id :bad :members (list :a :a)))
    (signals invalid-agent-group
      (make-agent-group :id :bad :type :unknown :members (list :a)))
    (signals invalid-agent-group
      (make-agent-group :id :bad :members (list :a) :coordinator :missing))
    (signals invalid-agent-group
      (make-agent-group-member :agent-id nil))
    (signals invalid-agent-group
      (make-agent-group-member :agent-id :a :role nil))
    (signals invalid-agent-group
      (make-agent-group-member :agent-id :a :allowed-capabilities (list 42)))
    (signals invalid-agent-group
      (make-agent-group-member :agent-id :a :metadata '(:odd)))
    ;; Dynamic groups accept membership changes while active; static groups do not.
    (start-agent-group group)
    (is (eq :active (agent-group-state group)))
    (is (agent-group-active-p group))
    (is (> (agent-group-revision group) 1))
    (add-agent-to-group group :reviewer :role :reviewer
                        :allowed-capabilities '(:review))
    (is (equal '(:lead :analyst :reviewer) (agent-group-member-ids group)))
    (signals invalid-agent-group
      (add-agent-to-group group :reviewer))
    (remove-agent-from-group group :reviewer)
    (is (equal '(:lead :analyst) (agent-group-member-ids group)))
    (signals invalid-agent-group
      (remove-agent-from-group group :missing))
    (remove-agent-from-group group :lead)
    (is (null (agent-group-coordinator group)))
    (add-agent-to-group group :lead :role :coordinator
                        :allowed-capabilities '(:research))
    (is (eq :lead (agent-group-coordinator group)))
    (drain-agent-group group :reason "draining")
    (is (eq :draining (agent-group-state group)))
    (signals invalid-agent-group
      (add-agent-to-group group :extra))
    (stop-agent-group group :reason "done")
    (is (eq :stopped (agent-group-state group)))
    (is (agent-group-stopped-p group))
    (is (equal '(:analyst :lead) (agent-group-member-ids group)))
    (dispose-agent-group group)
    (is (eq :disposed (agent-group-state group)))
    (is (agent-group-disposed-p group))
    (is (eq group (dispose-agent-group group)))
    (signals invalid-agent-group-transition
      (start-agent-group group))
    (signals invalid-agent-group-transition
      (stop-agent-group group))
    (let* ((report (agent-group-report group))
           (audit-events
             (remove-if-not
              (lambda (event)
                (and (typep event 'extension-event)
                     (eq (extension-event-kind event) :agent-group)))
              (session-log-events log))))
      (is (eq :team (getf report :id)))
      (is (eq :disposed (getf report :state)))
      (is (= 2 (length (getf report :members))))
      (is (eq :sequential (getf (getf report :strategy) :kind)))
      (is (>= (length audit-events) 8))
      (is (some (lambda (event)
                  (eq :member-added (getf (extension-event-data event) :event)))
                audit-events))
      (is (some (lambda (event)
                  (eq :active (getf (extension-event-data event) :event)))
                audit-events)))
    ;; Static group lifecycle and membership restrictions.
    (let ((static (make-agent-group
                   :id :static-team :type :static
                   :members (list :a :b) :strategy :parallel)))
      (is (eq :static (agent-group-type static)))
      (start-agent-group static)
      (signals invalid-agent-group
        (add-agent-to-group static :c))
      (signals invalid-agent-group
        (remove-agent-from-group static :a))
      (stop-agent-group static)
      (is (equal '(:a :b) (agent-group-member-ids static)))
      (is (eq :stopped (agent-group-state static)))
      (dispose-agent-group static)
      (is (agent-group-disposed-p static)))
    ;; Registry and one-shot creation API.
    (let* ((registry (make-agent-group-registry))
           (registered (create-agent-group
                        registry
                        '(:id :registry-team :type :static
                          :members (:a :b) :strategy :parallel))))
      (is (eq registered (find-agent-group registry :registry-team)))
      (is (equal '(:registry-team) (agent-group-registry-ids registry)))
      (is (= 1 (length (agent-group-registry-groups registry))))
      (signals duplicate-agent-group
        (register-agent-group
         registry (make-agent-group :id :registry-team :members (list :a))))
      (let ((one-shot (create-agent-group
                       '(:id :one-shot :type :hierarchical
                         :members (:lead :worker) :coordinator :lead))))
        (is (eq :one-shot (agent-group-id one-shot)))
        (is (eq :hierarchical (agent-group-type one-shot)))
        (is (eq :hierarchical
                (coordination-strategy-kind (agent-group-strategy one-shot)))))
      (is (eq registered (unregister-agent-group registry :registry-team)))
      (is (null (find-agent-group registry :registry-team)))
      (is (null (agent-group-registry-ids registry))))
    ;; Group coordination requires ACTIVE state and uses the group strategy/members.
    (let* ((coord-group
             (make-agent-group
              :id :coord-team :type :static
              :members (list (make-agent-group-member
                              :agent-id :worker :role :worker
                              :allowed-capabilities '(:x)))
              :coordinator nil :strategy :sequential))
           (executor (lambda (agent task context)
                       (declare (ignore context))
                       (list :agent agent :input (getf task :input)))))
      (signals invalid-agent-group
        (coordinate-agent-group coord-group "not-active"
                                (list :executor executor)))
      (start-agent-group coord-group)
      (let ((run (coordinate-agent-group
                  coord-group
                  (list :id "coord-task" :input "hello" :agent-id :worker)
                  (list :executor executor))))
        (is (eq :coord-team (getf run :group-id)))
        (is (eq :active (getf run :group-state)))
        (is (eq :completed (getf run :status)))
        (is (equal '((:agent :worker :input "hello"))
                   (agent-result-output (getf run :aggregated))))))))

(test rfc0005-agent-results-aggregation-and-conflict-resolution
  (let* ((r1 (make-agent-result
              :id "r1" :task-id "task-a" :agent-id :analyst :run-id "run-1"
              :status :completed :output '(:answer 42)
              :output-schema '(:type :object :required (:answer))
              :artifacts '("a.txt") :provenance '(:source :agent)
              :confidence 0.8 :metadata '(:priority 1 :evidence-score 2)))
         (r2 (make-agent-result
              :id "r2" :task-id "task-a" :agent-id :writer :run-id "run-2"
              :status :completed :output '(:answer 7)
              :artifacts '("b.txt") :provenance '(:source :agent)
              :confidence 0.5 :metadata '(:priority 5 :evidence-score 5)))
         (r3 (make-agent-result
              :id "r3" :task-id "task-b" :agent-id :analyst
              :status :completed :output '(:answer 42))))
    (is (string= "r1" (agent-result-id r1)))
    (is (equal "task-a" (agent-result-task-id r1)))
    (is (eq :analyst (agent-result-agent-id r1)))
    (is (string= "run-1" (agent-result-run-id r1)))
    (is (eq :completed (agent-result-status r1)))
    (is (agent-result-completed-p r1))
    (is (equal '(:answer 42) (agent-result-output r1)))
    (is (equal '(:type :object :required (:answer)) (agent-result-output-schema r1)))
    (is (equal '("a.txt") (agent-result-artifacts r1)))
    (is (equal '(:source :agent) (agent-result-provenance r1)))
    (is (= 0.8 (agent-result-confidence r1)))
    (is (realp (agent-result-created-at r1)))
    (is (equal '(:priority 1 :evidence-score 2) (agent-result-metadata r1)))
    (let ((output (agent-result-output r1)))
      (setf (getf output :answer) 0)
      (is (equal '(:answer 42) (agent-result-output r1))))
    (let* ((plist (agent-result-to-plist r1))
           (restored (agent-result-from-plist plist)))
      (is (equal plist (agent-result-to-plist restored)))
      (is (null (agent-result-from-plist nil))))
    (is (eq r1 (validate-agent-result
                r1 :expected-task-id "task-a" :expected-agent-id :analyst
                :allowed-agent-ids '(:analyst :writer)
                :available-artifacts '("a.txt" "b.txt"))))
    (signals invalid-agent-result
      (validate-agent-result r1 :expected-task-id "other"))
    (signals invalid-agent-result
      (validate-agent-result r1 :expected-agent-id :writer))
    (signals invalid-agent-result
      (validate-agent-result r1 :allowed-agent-ids '(:writer)))
    (signals invalid-agent-result
      (validate-agent-result r1 :available-artifacts '("b.txt")))
    (signals invalid-agent-result
      (validate-agent-result r1 :stale-before (+ (agent-result-created-at r1) 1)))
    (signals invalid-agent-result
      (make-agent-result :id "bad" :task-id "t" :agent-id :a
                         :output '(:wrong 1)
                         :output-schema '(:type :object :required (:answer))))
    (signals invalid-agent-result
      (make-agent-result :id "bad" :task-id "t" :agent-id :a
                         :output "x" :confidence 1.2))
    (signals invalid-agent-result
      (make-agent-result :id "bad" :task-id nil :agent-id :a :output "x"))
    (signals invalid-agent-result
      (make-agent-result :id "bad" :task-id "t" :agent-id :a
                         :metadata '(:odd)))
    (signals invalid-agent-result
      (validate-agent-results (list r1 r1)))
    (signals invalid-agent-result
      (validate-agent-results
       (list r1 (make-agent-result
                 :id "dup-source" :task-id "task-a" :agent-id :analyst
                 :output '(:other 1)))))
    (signals invalid-agent-result
      (validate-agent-results (list r1 r3)
                              :expected-task-ids '("task-a" "task-b" "task-c")))
    (is (equal (list r1 r3)
               (validate-agent-results (list r1 r3)
                                       :expected-task-ids '("task-a" "task-b"))))
    (is (results-conflict-p (list r1 r2)))
    (is (not (results-conflict-p (list r1 r3))))
    (let* ((r4 (make-agent-result :id "r4" :task-id "task-a" :agent-id :editor
                                  :output '(:answer 42)))
           (r5 (make-agent-result :id "r5" :task-id "task-a" :agent-id :editor-2
                                  :output '(:answer 42))))
      (is (not (results-conflict-p (list r1 r4 r5)))))
    ;; Conflict resolution policies.
    (let ((report (resolve-result-conflicts (list r1 r2) :policy :conflict-report)))
      (is (eq :unresolved (getf report :status)))
      (is (eq :conflict-report (getf report :resolution)))
      (is (= 1 (length (getf report :conflicts)))))
    (signals aggregation-conflict
      (resolve-result-conflicts (list r1 r2) :policy :fail))
    (let* ((priority (resolve-result-conflicts (list r1 r2) :policy :priority))
           (selected (first (getf priority :selected-results))))
      (is (eq :resolved (getf priority :status)))
      (is (eq :priority (getf priority :resolution)))
      (is (string= "r2" (agent-result-id selected)))
      (is (equal "r2" (getf (first (getf priority :selections)) :result-id))))
    (let ((evidence (resolve-result-conflicts (list r1 r2) :policy :evidence)))
      (is (eq :resolved (getf evidence :status)))
      (is (string= "r2" (agent-result-id (first (getf evidence :selected-results))))))
    (let* ((tie1 (make-agent-result
                  :id "tie1" :task-id "task-x" :agent-id :a
                  :output "one" :metadata '(:evidence-score 3)))
           (tie2 (make-agent-result
                  :id "tie2" :task-id "task-x" :agent-id :b
                  :output "two" :metadata '(:evidence-score 3)))
           (report (resolve-result-conflicts (list tie1 tie2) :policy :evidence)))
      (is (eq :unresolved (getf report :status))))
    (let* ((v1 (make-agent-result :id "v1" :task-id "task-v" :agent-id :a
                                  :output "A"))
           (v2 (make-agent-result :id "v2" :task-id "task-v" :agent-id :b
                                  :output "A"))
           (v3 (make-agent-result :id "v3" :task-id "task-v" :agent-id :c
                                  :output "B"))
           (vote (resolve-result-conflicts (list v1 v2 v3) :policy :vote))
           (tie (resolve-result-conflicts (list v1 v3) :policy :vote)))
      (is (eq :resolved (getf vote :status)))
      (is (string= "v1" (agent-result-id (first (getf vote :selected-results)))))
      (is (string= "Voting is not authoritative for factual claims."
                   (getf vote :warning)))
      (is (eq :unresolved (getf tie :status))))
    (let ((consensus (resolve-result-conflicts (list r1 r2) :policy :consensus)))
      (is (eq :unresolved (getf consensus :status)))
      (is (eq :consensus (getf consensus :resolution))))
    (let ((missing-reviewer
            (resolve-result-conflicts (list r1 r2) :policy :reviewer))
          (reviewed
            (resolve-result-conflicts
             (list r1 r2) :policy :reviewer
             :context (list :reviewer
                            (lambda (conflicts results context)
                              (declare (ignore conflicts results context))
                              (first (list r2)))))))
      (is (eq :requires-reviewer (getf missing-reviewer :status)))
      (is (getf missing-reviewer :requires-reviewer-p))
      (is (eq :resolved (getf reviewed :status)))
      (is (string= "r2" (agent-result-id (first (getf reviewed :selected-results))))))
    (let ((missing-approval
            (resolve-result-conflicts (list r1 r2) :policy :human-approval))
          (denied
            (resolve-result-conflicts
             (list r1 r2) :policy :human-approval
             :context (list :human-approval
                            (lambda (conflicts results context)
                              (declare (ignore conflicts results context))
                              '(:approved nil)))))
          (approved
            (resolve-result-conflicts
             (list r1 r2) :policy :human-approval
             :context (list :human-approval
                            (lambda (conflicts results context)
                              (declare (ignore conflicts results context))
                              r2)))))
      (is (eq :requires-human-approval (getf missing-approval :status)))
      (is (getf missing-approval :requires-human-approval-p))
      (is (eq :requires-human-approval (getf denied :status)))
      (is (eq :resolved (getf approved :status)))
      (is (string= "r2" (agent-result-id (first (getf approved :selected-results))))))
    ;; Aggregators.
    (let ((concatenated (aggregate-results :concatenate (list r1 r3) nil)))
      (is (eq :completed (agent-result-status concatenated)))
      (is (equal '((:answer 42) (:answer 42))
                 (agent-result-output concatenated)))
      (is (equal '("a.txt") (agent-result-artifacts concatenated)))
      (is (eq :concatenate
              (getf (agent-result-metadata concatenated) :aggregator))))
    (let* ((m1 (make-agent-result
                :id "m1" :task-id "task-m" :agent-id :a
                :output '(:x 1 :nested (:a 1))))
           (m2 (make-agent-result
                :id "m2" :task-id "task-m" :agent-id :b
                :output '(:x 2 :nested (:b 2))))
           (merged (aggregate-results :structured-merge (list m1 m2) nil)))
      (is (eq :completed (agent-result-status merged)))
      (is (equal '(:x 2 :nested (:a 1 :b 2))
                 (agent-result-output merged))))
    (let ((priority (aggregate-results :priority (list r1 r2) nil)))
      (is (eq :completed (agent-result-status priority)))
      (is (equal '(:answer 7) (agent-result-output priority)))
      (is (equal "r2" (getf (agent-result-metadata priority)
                            :selected-result-id))))
    (let* ((v1 (make-agent-result :id "v1" :task-id "task-v" :agent-id :a
                                  :output "A"))
           (v2 (make-agent-result :id "v2" :task-id "task-v" :agent-id :b
                                  :output "A"))
           (v3 (make-agent-result :id "v3" :task-id "task-v" :agent-id :c
                                  :output "B"))
           (voted (aggregate-results :vote (list v1 v2 v3) nil))
           (consensus (aggregate-results :consensus (list r1 r2) nil)))
      (is (eq :completed (agent-result-status voted)))
      (is (string= "A" (agent-result-output voted)))
      (is (eq :conflict (agent-result-status consensus)))
      (is (getf (agent-result-metadata consensus) :conflict-resolution)))
    (let ((reviewed
            (aggregate-results
             :reviewer (list r1 r2)
             (list :reviewer (lambda (conflicts results context)
                               (declare (ignore conflicts results context))
                               r2))))
          (no-reviewer (aggregate-results :reviewer (list r1 r2) nil)))
      (is (eq :completed (agent-result-status reviewed)))
      (is (equal '(:answer 7) (agent-result-output reviewed)))
      (is (eq :conflict (agent-result-status no-reviewer)))
      (is (getf (agent-result-metadata no-reviewer) :requires-reviewer-p)))
    (let ((custom
            (aggregate-results
             (lambda (results context)
               (declare (ignore context))
               (list :count (length results)))
             (list r1 r3) nil))
          (spec-custom
            (aggregate-results
             (list :aggregator :custom
                   :function (lambda (results context)
                               (declare (ignore context))
                               (list :spec-count (length results))))
             (list r1 r3) nil)))
      (is (equal '(:count 2) (agent-result-output custom)))
      (is (equal '(:spec-count 2) (agent-result-output spec-custom))))
    (signals invalid-coordination
      (aggregate-results :unknown-aggregator (list r1) nil))
    (signals invalid-agent-result
      (aggregate-results :concatenate (list r1 r1) nil))))

(test rfc0005-blackboard-strategies-and-dynamic-collaboration
  (let* ((board (create-shared-context
                 :shared-group :default-access-policy :group
                 :metadata '(:scope :group)))
         (a1 (blackboard-publish
              board :id :a1 :owner :agent-a :content '(:claim 1)
              :schema '(:type :object :required (:claim))
              :provenance '(:source-agent :agent-a)
              :trust-level :untrusted :metadata '(:kind :fact))))
    (is (eq :shared-group (blackboard-id board)))
    (is (eq :group (blackboard-default-access-policy board)))
    (is (equal '(:scope :group) (blackboard-metadata board)))
    (is (eq :a1 (shared-artifact-id a1)))
    (is (= 1 (shared-artifact-version a1)))
    (is (eq :agent-a (shared-artifact-owner a1)))
    (is (eq :group (shared-artifact-access-policy a1)))
    (is (equal '(:type :object :required (:claim)) (shared-artifact-schema a1)))
    (is (equal '(:source-agent :agent-a) (shared-artifact-provenance a1)))
    (is (eq :untrusted (shared-artifact-trust-level a1)))
    (is (realp (shared-artifact-created-at a1)))
    (is (realp (shared-artifact-updated-at a1)))
    (is (equal '(:claim 1) (shared-artifact-content a1)))
    (is (equal '(:kind :fact) (shared-artifact-metadata a1)))
    (let ((content (shared-artifact-content a1)))
      (setf (getf content :claim) 99)
      (is (equal '(:claim 1) (shared-artifact-content a1))))
    (is (eq a1 (blackboard-artifact board :a1)))
    (is (= 1 (length (blackboard-artifacts board))))
    (is (= 1 (length (blackboard-snapshot board :reader :agent-b))))
    (let* ((a2 (blackboard-update
                board :a1 :expected-version 1 :content '(:claim 2)
                :writer :agent-a))
           (history (blackboard-artifact-history board :a1)))
      (is (= 2 (shared-artifact-version a2)))
      (is (equal '(:claim 2) (shared-artifact-content a2)))
      (is (= (shared-artifact-created-at a1) (shared-artifact-created-at a2)))
      (is (>= (shared-artifact-updated-at a2) (shared-artifact-updated-at a1)))
      (is (= 2 (length history)))
      (is (= 1 (shared-artifact-version (first history))))
      (is (= 2 (shared-artifact-version (second history))))
      (is (equal '(:claim 1)
                 (shared-artifact-content (blackboard-artifact board :a1 :version 1))))
      (signals blackboard-version-conflict
        (blackboard-update board :a1 :expected-version 1 :content '(:claim 3)))
      (signals invalid-blackboard
        (blackboard-update board :a1 :expected-version 0 :content '(:claim 3))))
    (signals unknown-blackboard-artifact
      (blackboard-artifact board :missing))
    (signals unknown-blackboard-artifact
      (blackboard-update board :missing :expected-version 1 :content nil))
    (signals invalid-blackboard
      (blackboard-publish board :id :a1 :owner :agent-a :content '(:claim 9)))
    (signals invalid-blackboard
      (blackboard-publish board :id :bad-schema :owner :agent-a
                          :content '(:wrong 1)
                          :schema '(:type :object :required (:claim))))
    (signals invalid-blackboard
      (blackboard-publish board :id :bad-content :owner :agent-a
                          :content (list (cons :dotted 1))))
    (signals blackboard-access-denied
      (blackboard-update board :a1 :expected-version 2 :content '(:claim 3)
                         :writer :agent-b))
    (let ((updated (update-shared-context
                    board :a1 :expected-version 2 :content '(:claim 3)
                    :writer :agent-a)))
      (is (= 3 (shared-artifact-version updated)))
      (is (equal '(:claim 3) (shared-artifact-content updated))))
    (let* ((task-artifact (publish-task-artifact
                           board "task-1" '(:result 42)
                           :artifact-id :task-art :owner :agent-a))
           (retrieved (retrieve-task-artifact
                       board "task-1" :task-art :reader :agent-a)))
      (is (eq :task-art (shared-artifact-id task-artifact)))
      (is (equal '(:result 42) (shared-artifact-content retrieved)))
      (is (equal "task-1" (getf (shared-artifact-provenance retrieved) :task-id)))
      (signals invalid-blackboard
        (retrieve-task-artifact board "task-2" :task-art)))
    (let* ((private-board (make-blackboard :id :private-board))
           (private-artifact (blackboard-publish
                              private-board :id :secret :owner :agent-a
                              :content "hidden" :access-policy :private))
           (limited (blackboard-publish
                     private-board :id :limited :owner :agent-a
                     :content "limited"
                     :access-policy '(:mode :private :readers (:agent-b)))))
      (is (eq :private (shared-artifact-access-policy private-artifact)))
      (is (eq private-artifact
              (blackboard-artifact private-board :secret :reader :agent-a)))
      (signals blackboard-access-denied
        (blackboard-artifact private-board :secret :reader :agent-b))
      (is (eq limited
              (blackboard-artifact private-board :limited :reader :agent-b)))
      (signals blackboard-access-denied
        (blackboard-artifact private-board :limited :reader :agent-c))
      (is (= 2 (length (blackboard-snapshot private-board :reader :agent-a))))
      (is (= 1 (length (blackboard-snapshot private-board :reader :agent-b))))
      (let* ((target-board (make-blackboard :id :target-board))
             (shared (share-agent-context
                      private-board target-board
                      '(:mode :private :readers (:agent-b))
                      :owner :agent-a)))
        (is (eq :untrusted (shared-artifact-trust-level shared)))
        (is (eq :private-board
                (getf (shared-artifact-provenance shared) :source-blackboard)))
        (is (= 2 (length (shared-artifact-content shared)))))))

  ;; Coordination strategies, blackboard strategy, and dynamic adjustments.
  (let* ((members (list (make-agent-group-member
                         :agent-id :a :role :worker
                         :allowed-capabilities '(:research))
                        (make-agent-group-member
                         :agent-id :b :role :worker
                         :allowed-capabilities '(:market))))
         (ctx (list :members members
                    :executor
                    (lambda (agent task context)
                      (list :output
                            (list :agent agent
                                  :task (getf task :id)
                                  :previous
                                  (length (getf context :previous-results)))))))
         (tasks (list (list :id "s1" :input "one"
                            :required-capabilities '(:research))
                      (list :id "s2" :input "two"
                            :required-capabilities '(:market))))
         (strategy (make-sequential-coordination-strategy
                    :policy '(:aggregator :concatenate)))
         (run (run-coordination-strategy strategy tasks ctx))
         (plan (getf run :plan)))
    (is (eq :sequential (coordination-strategy-kind strategy)))
    (is (eq :sequential (coordination-strategy-name strategy)))
    (is (equal '(:aggregator :concatenate)
               (coordination-strategy-policy strategy)))
    (is (eq :sequential (getf plan :kind)))
    (is (= 2 (length (getf plan :assignments))))
    (is (eq :completed (getf run :status)))
    (is (eq :completed (agent-result-status (getf run :aggregated))))
    (is (equal '((:agent :a :task "s1" :previous 0)
                 (:agent :b :task "s2" :previous 1))
               (agent-result-output (getf run :aggregated))))
    (is (equal '(:a :b) (mapcar (lambda (result)
                                  (agent-result-agent-id result))
                                (getf run :results))))
    (is (equal '(:completed :completed)
               (mapcar (lambda (result)
                         (agent-result-status result))
                       (getf run :results))))
    (is (equal '(:finalized) (list (getf (getf run :finalized) :status))))
    (is (= 2 (length (collect-coordination-results strategy plan ctx))))
    ;; Sequential failure stops downstream assignments when configured.
    (let* ((failure-strategy
             (make-sequential-coordination-strategy
              :policy '(:stop-on-error t)))
           (failure-run
             (run-coordination-strategy
              failure-strategy
              (list (list :id "f1" :agent-id :a)
                    (list :id "f2" :agent-id :b))
              (list :members members
                    :executor (lambda (agent task context)
                                (declare (ignore task context))
                                (if (eq agent :a)
                                    (error "sequential boom")
                                    (list :output agent)))))))
      (is (eq :failed (getf failure-run :status)))
      (is (= 1 (length (getf failure-run :results))))
      (is (= 1 (length (getf (getf failure-run :plan)
                            :skipped-assignment-ids))))
      (is (eq 'simple-error
              (getf (agent-result-metadata (first (getf failure-run :results)))
                    :error-type))))
    (signals invalid-coordination
      (run-coordination-strategy
       (make-parallel-coordination-strategy :policy '(:max-concurrency 0))
       (list :id "bad" :agent-id :a)
       (list :members members
             :executor (lambda (agent task context)
                         (declare (ignore agent task context))
                         "x"))))
    ;; Parallel strategy preserves plan order in results and bounds concurrency.
    (let* ((parallel (make-parallel-coordination-strategy
                      :policy '(:max-concurrency 2)))
           (parallel-tasks (list (list :id "p1" :agent-id :a :input 1)
                                 (list :id "p2" :agent-id :b :input 2)
                                 (list :id "p3" :agent-id :a :input 3)))
           (parallel-run
             (run-coordination-strategy
              parallel parallel-tasks
              (list :members members
                    :executor (lambda (agent task context)
                                (declare (ignore context))
                                (list :agent agent :input (getf task :input)))))))
      (is (eq :parallel (coordination-strategy-kind parallel)))
      (is (= 2 (getf (getf parallel-run :plan) :max-concurrency)))
      (is (eq :completed (getf parallel-run :status)))
      (is (equal '((:agent :a :input 1)
                   (:agent :b :input 2)
                   (:agent :a :input 3))
                 (agent-result-output (getf parallel-run :aggregated)))))
    ;; Hierarchical strategy orders leads before workers and records parent links.
    (let* ((hier-members (list (make-agent-group-member :agent-id :lead :role :lead)
                               (make-agent-group-member :agent-id :w1 :role :worker)
                               (make-agent-group-member :agent-id :w2 :role :worker)))
           (hier (make-hierarchical-coordination-strategy))
           (hier-run
             (run-coordination-strategy
              hier
              (list (list :id "h1" :agent-id :lead :input 1)
                    (list :id "h2" :agent-id :w1 :input 2)
                    (list :id "h3" :agent-id :w2 :input 3))
              (list :members hier-members
                    :coordinator :lead
                    :hierarchy '(:lead (:w1 :w2))
                    :executor (lambda (agent task context)
                                (declare (ignore context))
                                (list :agent agent :task (getf task :id)))))))
      (is (eq :hierarchical (coordination-strategy-kind hier)))
      (is (eq :completed (getf hier-run :status)))
      (let ((assignments (getf (getf hier-run :plan) :assignments)))
        (is (equal '("h1" "h2" "h3")
                   (mapcar (lambda (assignment) (getf assignment :task-id))
                           assignments)))
        (is (= 0 (getf (first assignments) :level)))
        (is (eq :lead (getf (second assignments) :parent-agent-id)))
        (is (eq :lead (getf (third assignments) :parent-agent-id)))))
    ;; Supervisor-worker reassigns a failed worker once and records the decision.
    (let* ((worker-members
             (list (make-agent-group-member :agent-id :sup :role :supervisor)
                   (make-agent-group-member
                    :agent-id :w1 :role :worker
                    :allowed-capabilities '(:build))
                   (make-agent-group-member
                    :agent-id :w2 :role :worker
                    :allowed-capabilities '(:build))))
           (supervisor (make-supervisor-worker-coordination-strategy))
           (supervisor-run
             (run-coordination-strategy
              supervisor
              (list :id "sw" :input "build" :required-capabilities '(:build))
              (list :members worker-members
                    :executor (lambda (agent task context)
                                (declare (ignore task context))
                                (if (eq agent :w1)
                                    (error "worker failure")
                                    (list :output (list :agent agent))))))))
      (is (eq :supervisor-worker (coordination-strategy-kind supervisor)))
      (is (eq :completed (getf supervisor-run :status)))
      (is (equal '((:agent :w2))
                 (agent-result-output (getf supervisor-run :aggregated))))
      (is (eq :sup (getf (getf supervisor-run :plan) :supervisor-id)))
      (let ((decisions (getf (getf supervisor-run :plan) :supervisor-decisions)))
        (is (= 1 (length decisions)))
        (is (eq :reassign (getf (first decisions) :action)))
        (is (eq :w1 (getf (first decisions) :from)))
        (is (eq :w2 (getf (first decisions) :to)))))
    ;; Debate/review gathers proposals and passes them to the reviewer.
    (let* ((debate-members
             (list (make-agent-group-member :agent-id :p1 :role :proposer)
                   (make-agent-group-member :agent-id :p2 :role :proposer)
                   (make-agent-group-member :agent-id :rev :role :reviewer)))
           (debate (make-debate-review-coordination-strategy))
           (reviewer-saw-proposals nil)
           (debate-run
             (run-coordination-strategy
              debate (list :id "d1" :input "question")
              (list :members debate-members
                    :executor
                    (lambda (agent task context)
                      (declare (ignore task))
                      (if (eq agent :rev)
                          (progn
                            (setf reviewer-saw-proposals
                                  (length (getf context :proposals)))
                            (list :output
                                  (list :final
                                        (mapcar #'agent-result-output
                                                (getf context :proposals)))))
                          (list :output (list :proposal agent))))))))
      (is (eq :debate-review (coordination-strategy-kind debate)))
      (is (= 2 reviewer-saw-proposals))
      (is (eq :completed (getf debate-run :status)))
      (is (equal '(:final ((:proposal :p1) (:proposal :p2)))
                 (agent-result-output (getf debate-run :aggregated))))
      (is (eq :rev (getf (agent-result-metadata (getf debate-run :aggregated))
                         :reviewer-id)))
      (is (equal :reviewer
                 (getf (first (getf (agent-result-metadata
                                     (getf debate-run :aggregated))
                                    :task-outputs))
                       :source))))
    ;; Blackboard strategy stores versioned input/output artifacts.
    (let* ((bb (make-blackboard :id :strategy-board))
           (blackboard-strategy
             (make-blackboard-coordination-strategy :blackboard bb))
           (blackboard-run
             (run-coordination-strategy
              blackboard-strategy
              (list :id "b1" :agent-id :a :input "payload")
              (list :members (list (make-agent-group-member :agent-id :a))
                    :executor
                    (lambda (agent task context)
                      (declare (ignore agent task))
                      (list :output
                            (list :snapshot
                                  (length (getf context :blackboard-snapshot)))))))))
      (is (eq :completed (getf blackboard-run :status)))
      (is (eq :strategy-board (getf (getf blackboard-run :plan) :blackboard-id)))
      (is (= 2 (length (getf (getf blackboard-run :plan)
                            :blackboard-artifact-ids))))
      (is (= 2 (length (blackboard-artifacts bb))))
      (is (equal '((:snapshot 1))
                 (agent-result-output (getf blackboard-run :aggregated))))
      (let ((result-artifact (find-if (lambda (artifact)
                                        (member (shared-artifact-owner artifact)
                                                '(:a)))
                                      (blackboard-artifacts bb))))
        (is (eq :untrusted (shared-artifact-trust-level result-artifact)))
        (is (equal :untrusted
                   (getf (shared-artifact-provenance result-artifact)
                         :trust-level)))))
    ;; Dynamic collaboration applies adjustments and records an audit trail.
    (let* ((dynamic-members
             (list (make-agent-group-member :agent-id :a :role :worker)
                   (make-agent-group-member :agent-id :b :role :worker)))
           (dynamic (make-dynamic-coordination-strategy))
           (dynamic-seen '())
           (dynamic-run
             (run-coordination-strategy
              dynamic
              (list (list :id "dy1" :agent-id :a :input 1)
                    (list :id "dy2" :agent-id :a :input 2))
              (list :members dynamic-members
                    :dynamic-planner
                    (lambda (state context)
                      (declare (ignore context))
                      (when (= 1 (length (getf state :results)))
                        (list (list :action :reassign-task
                                    :task-id "dy2" :agent-id :b :reason "load")
                              (list :action :raise-priority
                                    :task-id "dy2" :priority 5 :reason "priority")
                              (list :action :add-agent
                                    :agent-id :c :reason "capacity")
                              (list :action :change-aggregation-policy
                                    :aggregator :concatenate :reason "override"))))
                    :executor
                    (lambda (agent task context)
                      (declare (ignore context))
                      (push (list agent (getf task :id)) dynamic-seen)
                      (list :output (list agent (getf task :id))))))))
      (is (eq :dynamic (coordination-strategy-kind dynamic)))
      (is (eq :completed (getf dynamic-run :status)))
      (is (equal '((:a "dy1") (:b "dy2"))
                 (reverse dynamic-seen)))
      (is (equal '((:a "dy1") (:b "dy2"))
                 (agent-result-output (getf dynamic-run :aggregated))))
      (let ((audit (getf (getf dynamic-run :plan) :audit)))
        (is (= 4 (length audit)))
        (is (equal '(:reassign-task :raise-priority :add-agent
                     :change-aggregation-policy)
                   (mapcar (lambda (entry) (getf entry :action)) audit)))
        (is (member :c (getf (getf dynamic-run :plan) :dynamic-agents)
                    :test #'eq))))
    ;; Human approval adjustment pauses the dynamic run when no callback exists.
    (let* ((approval-run
             (run-coordination-strategy
              (make-dynamic-coordination-strategy)
              (list (list :id "agent-1" :agent-id :a)
                    (list :id "agent-2" :agent-id :a))
              (list :members (list (make-agent-group-member :agent-id :a))
                    :dynamic-planner
                    (lambda (state context)
                      (declare (ignore context))
                      (when (= 1 (length (getf state :results)))
                        (list :action :request-human-approval
                              :reason "risk")))
                    :executor (lambda (agent task context)
                                (declare (ignore agent task context))
                                (list :output :ok))))))
      (is (eq :waiting-approval (getf (getf approval-run :plan) :status)))
      (is (getf (getf approval-run :plan) :human-approval-requested))
      (is (= 1 (length (getf approval-run :results))))
      (is (equal :pending
                 (getf (first (getf (getf approval-run :plan) :audit))
                       :status))))))

(test rfc0005-security-aware-selection-and-execution-budget-feedback
  ;; Strategy selection evaluates Security Manager policy per candidate and records
  ;; the decision on the plan assignment.
  (let* ((manager
           (make-security-manager
            :name "rfc0005-selection-manager"
            :policies
            (list
             (make-security-policy
              :id :block-agent-selection :priority 10
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (let* ((data (security-request-data request))
                       (metadata (getf data :metadata)))
                  (when (and (eq (getf data :action) :agent-dispatch)
                             (or (eq (getf data :resource) :blocked)
                                 (equal (getf metadata :task-id) "denied-task")))
                    (make-policy-decision
                     :decision :deny
                     :reason "blocked agent selection"
                     :matched-rules '(:block-agent-selection)))))))))
         (principal (make-security-principal :id :tester :kind :agent))
         (members
           (list (make-agent-group-member :agent-id :blocked :role :worker)
                 (make-agent-group-member :agent-id :allowed :role :worker)))
         (strategy (make-sequential-coordination-strategy)))
    (let* ((seen '())
           (run
             (run-coordination-strategy
              strategy (list :id "s1" :input "one")
              (list :members members :security-manager manager :principal principal
                    :executor
                    (lambda (agent task context)
                      (declare (ignore context))
                      (push (list (getf task :id) agent) seen)
                      (list :output (list :agent agent))))))
           (assignment (first (getf (getf run :plan) :assignments)))
           (decision (getf assignment :security-decision)))
      (is (eq :completed (getf run :status)))
      (is (equal '(("s1" :allowed)) (reverse seen)))
      (is (eq :allowed (getf assignment :agent-id)))
      (is (member (getf decision :decision) '(:allow :allow-with-constraints)
                  :test #'eq)))
    ;; Explicit selection denied by policy surfaces AGENT-SELECTION-DENIED.
    (handler-case
        (progn
          (run-coordination-strategy
           strategy (list :id "s2" :agent-id :blocked :input "two")
           (list :members members :security-manager manager :principal principal
                 :executor (lambda (agent task context)
                             (declare (ignore agent task context))
                             (list :output :never))))
          (is nil "expected policy denial"))
      (agent-selection-denied (condition)
        (is (eq :blocked (agent-selection-denied-agent-id condition)))
        (is (equal "s2" (agent-selection-denied-task-id condition)))
        (is (equal '(:blocked) (agent-selection-denied-denied-agent-ids condition)))
        (is (typep (agent-selection-denied-decision condition) 'policy-decision))
        (is (search "blocked" (agent-selection-denied-reason condition)))))
    ;; When every candidate is denied the failure lists all denied agents.
    (handler-case
        (progn
          (run-coordination-strategy
           strategy (list :id "s3" :input "three")
           (list :members (list (make-agent-group-member
                                 :agent-id :blocked :role :worker))
                 :security-manager manager :principal principal
                 :executor (lambda (agent task context)
                             (declare (ignore agent task context))
                             (list :output :never))))
          (is nil "expected all-denied selection failure"))
      (agent-selection-denied (condition)
        (is (equal '(:blocked)
                   (agent-selection-denied-denied-agent-ids condition)))))
    ;; Policies can branch on the injected security principal.
    (let ((principal-aware
            (make-security-manager
             :policies
             (list
              (make-security-policy
               :id :deny-untrusted :priority 5
               :function
               (lambda (manager request)
                 (declare (ignore manager))
                 (let ((data (security-request-data request)))
                   (when (and (eq (getf data :action) :agent-dispatch)
                              (eq (getf (getf data :principal) :id) :untrusted))
                     (make-policy-decision
                      :decision :deny
                      :reason "untrusted principal")))))))))
      (handler-case
          (progn
            (run-coordination-strategy
             strategy (list :id "p1" :input "principal")
             (list :members (list (make-agent-group-member
                                   :agent-id :allowed :role :worker))
                   :security-manager principal-aware
                   :principal (make-security-principal :id :untrusted :kind :agent)
                   :executor (lambda (agent task context)
                               (declare (ignore agent task context))
                               (list :output :never))))
            (is nil "expected principal-aware denial"))
        (agent-selection-denied (condition)
          (is (search "untrusted" (agent-selection-denied-reason condition)))))
      (let ((run
              (run-coordination-strategy
               strategy (list :id "p2" :input "principal")
               (list :members (list (make-agent-group-member
                                     :agent-id :allowed :role :worker))
                     :security-manager principal-aware
                     :principal (make-security-principal :id :trusted :kind :agent)
                     :executor (lambda (agent task context)
                                 (declare (ignore agent task context))
                                 (list :output :allowed))))))
        (is (eq :completed (getf run :status)))))

    ;; Coordinator selection applies Security Manager decisions and budget feedback.
    (let* ((registry
             (make-agent-descriptor-registry
              :descriptors
              (list (make-agent-descriptor :id :blocked :capabilities '(:work))
                    (make-agent-descriptor :id :allowed :capabilities '(:work)))))
           (coordinator
             (make-orchestration-coordinator
              :id :secure-coordinator :agent-registry registry
              :security-manager manager :principal principal)))
      (coordinator-submit-task coordinator :id "ct1" :title "Coordinator Task")
      (let ((handoff (coordinator-dispatch-task
                      coordinator "ct1" :required-capabilities '(:work))))
        (is (eq :allowed (handoff-to-agent handoff))))
      (coordinator-submit-task coordinator :id "ct2" :title "Denied Coordinator Task")
      (handler-case
          (progn
            (coordinator-dispatch-task coordinator "ct2" :agent-id :blocked)
            (is nil "expected coordinator denial"))
        (agent-selection-denied (condition)
          (is (eq :blocked (agent-selection-denied-agent-id condition)))
          (is (equal "ct2" (agent-selection-denied-task-id condition)))
          (is (typep (agent-selection-denied-decision condition) 'policy-decision))))
      (let ((report (coordinator-report coordinator)))
        (is (equal "rfc0005-selection-manager"
                   (getf report :security-manager)))
        (is (listp (getf report :budget-feedback)))))

    (let* ((registry
             (make-agent-descriptor-registry
              :descriptors
              (list (make-agent-descriptor :id :a :capabilities '(:work))
                    (make-agent-descriptor :id :b :capabilities '(:work)))))
           (feedback (make-coordination-budget-feedback
                      :limits '(:a (:turns 1) :b (:turns 1))))
           (coordinator
             (make-orchestration-coordinator
              :id :feedback-coordinator :agent-registry registry
              :principal principal :budget-feedback feedback)))
      (coordinator-submit-task coordinator :id "fb1" :title "Feedback 1")
      (is (eq :a (handoff-to-agent
                  (coordinator-dispatch-task coordinator "fb1"
                                             :required-capabilities '(:work)))))
      (coordinator-record-agent-usage coordinator :a '(:turns 1 :tokens 10))
      (coordinator-submit-task coordinator :id "fb2" :title "Feedback 2")
      (is (eq :b (handoff-to-agent
                  (coordinator-dispatch-task coordinator "fb2"
                                             :required-capabilities '(:work)))))
      (coordinator-record-agent-usage coordinator :b '(:turns 1 :tokens 20))
      (coordinator-submit-task coordinator :id "fb3" :title "Feedback 3")
      (handler-case
          (progn
            (coordinator-dispatch-task coordinator "fb3"
                                       :required-capabilities '(:work))
            (is nil "expected exhausted feedback denial"))
        (agent-selection-denied (condition)
          (is (equal '(:a :b)
                     (sort (copy-list
                            (agent-selection-denied-denied-agent-ids condition))
                           #'string< :key #'symbol-name)))))
      (let* ((snapshot (coordination-budget-feedback-snapshot feedback))
             (a-entry (find :a snapshot
                            :key (lambda (entry) (getf entry :agent-id))))
             (b-entry (find :b snapshot
                            :key (lambda (entry) (getf entry :agent-id)))))
        (is (getf a-entry :exhausted-p))
        (is (getf b-entry :exhausted-p))
        (is (= 10 (getf (getf a-entry :used) :tokens)))
        (is (= 20 (getf (getf b-entry :used) :tokens)))))
    (let* ((budget (make-orchestration-budget :id :coord-budget :max-turns 0))
           (registry
             (make-agent-descriptor-registry
              :descriptors
              (list (make-agent-descriptor :id :a :capabilities '(:work)))))
           (coordinator
             (make-orchestration-coordinator
              :id :exhausted-coordinator :agent-registry registry
              :budget budget)))
      (coordinator-submit-task coordinator :id "eb1" :title "Exhausted")
      (signals orchestration-budget-exceeded
        (coordinator-dispatch-task coordinator "eb1"
                                   :required-capabilities '(:work)))))

  ;; Strategy planning consumes budget feedback so sequential tasks spread over
  ;; agents according to recorded load and limits.
  (let* ((feedback (make-coordination-budget-feedback
                    :limits '(:a (:turns 1) :b (:turns 2))))
         (members
           (list (make-agent-group-member :agent-id :a :role :worker)
                 (make-agent-group-member :agent-id :b :role :worker)))
         (seen '())
         (strategy (make-sequential-coordination-strategy))
         (run
           (run-coordination-strategy
            strategy
            (list (list :id "f1") (list :id "f2"))
            (list :members members :budget-feedback feedback
                  :executor
                  (lambda (agent task context)
                    (declare (ignore context))
                    (push (list agent (getf task :id)) seen)
                    (list :output agent
                          :metadata (list :usage '(:turns 1 :tokens 4
                                                   :tool-calls 1))))))))
    (is (eq :completed (getf run :status)))
    (is (equal '((:a "f1") (:b "f2")) (reverse seen)))
    (let* ((snapshot (coordination-budget-feedback-snapshot feedback))
           (a-entry (find :a snapshot
                          :key (lambda (entry) (getf entry :agent-id))))
           (b-entry (find :b snapshot
                          :key (lambda (entry) (getf entry :agent-id)))))
      (is (getf a-entry :exhausted-p))
      (is (= 4 (getf (getf a-entry :used) :tokens)))
      (is (= 4 (getf (getf b-entry :used) :tokens)))
      (is (not (getf b-entry :exhausted-p))))
    (handler-case
        (progn
          (run-coordination-strategy
           strategy (list :id "f3" :agent-id :a)
           (list :members members :budget-feedback feedback
                 :executor (lambda (agent task context)
                             (declare (ignore agent task context))
                             (list :output :never))))
          (is nil "expected exhausted feedback denial"))
      (agent-selection-denied (condition)
        (is (equal '(:a) (agent-selection-denied-denied-agent-ids condition))))))

  ;; Root orchestration budget stops execution and result usage is charged back.
  (let* ((budget (make-orchestration-budget :id :root-turns :max-turns 1))
         (members (list (make-agent-group-member :agent-id :a :role :worker)))
         (seen '())
         (run
           (run-coordination-strategy
            (make-sequential-coordination-strategy)
            (list (list :id "b1") (list :id "b2"))
            (list :members members :budget budget
                  :executor
                  (lambda (agent task context)
                    (declare (ignore agent context))
                    (push (getf task :id) seen)
                    (list :output (list :task (getf task :id))))))))
    (is (eq :budget-exceeded (getf (getf run :plan) :status)))
    (is (eq :budget-exceeded (getf run :status)))
    (is (equal '("b1") (reverse seen)))
    (is (= 2 (length (getf run :results))))
    (is (eq :completed (agent-result-status (first (getf run :results)))))
    (let ((skipped-result (second (getf run :results))))
      (is (eq :failed (agent-result-status skipped-result)))
      (is (getf (agent-result-metadata skipped-result) :budget-exceeded-p)))
    (is (= 1 (budget-used budget :turns))))
  (let* ((budget (make-orchestration-budget :id :root-tokens
                                            :max-turns 3 :max-tokens 5))
         (feedback (make-coordination-budget-feedback))
         (members (list (make-agent-group-member :agent-id :a :role :worker)))
         (run
           (run-coordination-strategy
            (make-sequential-coordination-strategy)
            (list (list :id "tok1" :agent-id :a)
                  (list :id "tok2" :agent-id :a))
            (list :members members :budget budget :budget-feedback feedback
                  :executor
                  (lambda (agent task context)
                    (declare (ignore agent task context))
                    (list :output :ok
                          :metadata (list :usage
                                          '(:tokens 4 :tool-calls 1))))))))
    (is (eq :budget-exceeded (getf run :status)))
    (is (= 2 (length (getf run :results))))
    (let ((first-result (first (getf run :results)))
          (second-result (second (getf run :results))))
      (is (eq :completed (agent-result-status first-result)))
      (is (eq :failed (agent-result-status second-result)))
      (is (getf (agent-result-metadata second-result) :budget-exceeded-p))
      (is (eq :orchestration-budget-exceeded
              (getf (agent-result-metadata second-result) :error-type))))
    (is (= 2 (budget-used budget :turns)))
    (is (= 1 (budget-used budget :tool-calls)))
    (is (= 4 (budget-used budget :tokens)))
    (let* ((snapshot (coordination-budget-feedback-snapshot feedback))
           (entry (first snapshot)))
      (is (= 1 (length snapshot)))
      (is (= 2 (getf (getf entry :used) :turns)))
      (is (= 8 (getf (getf entry :used) :tokens)))
      (is (= 2 (getf (getf entry :used) :tool-calls))))))

(test rfc0005-durable-collaboration-projection-and-crash-recovery
  ;; Agent group snapshots project and restore across log serialization, and
  ;; restored groups keep appending durable audit events.
  (let* ((log (make-session-log))
         (group
           (make-agent-group
            :id :persist-team :name "Persisted Team" :type :dynamic
            :members (list (make-agent-group-member :agent-id :a :role :worker))
            :strategy :sequential :policy '(:access :group)
            :metadata '(:team "persisted") :log log)))
    (start-agent-group group)
    (add-agent-to-group group :b :role :worker)
    (let* ((decoded (decode-session-log (encode-session-log log)))
           (projected (project-agent-group decoded :persist-team))
           (restored (restore-agent-group decoded :persist-team)))
      (is (eq :persist-team (getf projected :id)))
      (is (equal '(:a :b)
                 (mapcar (lambda (member) (getf member :agent-id))
                         (getf projected :members))))
      (is (eq :active (getf projected :state)))
      (is (eq :active (agent-group-state restored)))
      (is (equal '(:a :b) (agent-group-member-ids restored)))
      (is (equal '(:access :group) (agent-group-policy restored)))
      (is (equal '(:team "persisted") (agent-group-metadata restored)))
      (add-agent-to-group restored :c :role :worker)
      (let* ((decoded2 (decode-session-log (encode-session-log decoded)))
             (restored2 (restore-agent-group decoded2 :persist-team)))
        (is (equal '(:a :b :c) (agent-group-member-ids restored2)))
        (is (>= (agent-group-revision restored2) 3))))
    (let ((state (project-orchestration-state log)))
      (is (some (lambda (entry) (eq :persist-team (getf entry :id)))
                (getf state :agent-groups)))))

  ;; Blackboard artifact snapshots and version history persist and continue after
  ;; restore and log serialization.
  (let* ((log (make-session-log))
         (board (make-blackboard :id :persist-board :target log
                                 :metadata '(:scope :group)))
         (a1 (blackboard-publish board :id :a1 :owner :a
                                 :content '(:v 1) :provenance '(:source :a)))
         (a2 (blackboard-update board :a1 :expected-version 1
                                :content '(:v 2) :writer :a)))
    (is (= 1 (shared-artifact-version a1)))
    (is (= 2 (shared-artifact-version a2)))
    (let* ((decoded (decode-session-log (encode-session-log log)))
           (restored (restore-blackboard decoded :persist-board)))
      (is (= 2 (length (blackboard-artifact-history restored :a1))))
      (is (= 2 (shared-artifact-version (blackboard-artifact restored :a1))))
      (is (equal '(:v 1)
                 (shared-artifact-content
                  (blackboard-artifact restored :a1 :version 1))))
      (let ((a3 (blackboard-update restored :a1 :expected-version 2
                                   :content '(:v 3) :writer :a)))
        (is (= 3 (shared-artifact-version a3))))
      (let* ((decoded2 (decode-session-log (encode-session-log decoded)))
             (restored2 (restore-blackboard decoded2 :persist-board)))
        (is (= 3 (shared-artifact-version (blackboard-artifact restored2 :a1))))
        (is (= 3 (length (blackboard-artifact-history restored2 :a1))))))
    (let ((state (project-orchestration-state log)))
      (is (some (lambda (entry) (eq :persist-board (getf entry :id)))
                (getf state :blackboards)))))

  ;; Coordination runs persist planned/dispatched/finalized events; normal runs
  ;; restore their final status while crash-truncated runs are recoverable.
  (let* ((log (make-session-log))
         (members (list (make-agent-group-member :agent-id :a :role :worker)))
         (run
           (run-coordination-strategy
            (make-sequential-coordination-strategy)
            (list (list :id "r1" :input "durable"))
            (list :members members :event-log log :run-id "run-durable"
                  :executor
                  (lambda (agent task context)
                    (declare (ignore task context))
                    (list :output (list :agent agent)))))))
    (is (eq :completed (getf run :status)))
    (is (equal "run-durable" (getf run :id)))
    (let ((events (ailh-orchestration::coordination-run-extension-events log :run-id "run-durable")))
      (is (= 3 (length events)))
      (is (equal '(:planned :dispatched :finalized)
                 (mapcar (lambda (event)
                           (getf (extension-event-data event) :action))
                         events))))
    (let* ((decoded (decode-session-log (encode-session-log log)))
           (projected (project-coordination-run decoded "run-durable"))
           (restored (restore-coordination-run decoded "run-durable")))
      (is (equal "run-durable" (getf projected :run-id)))
      (is (eq :completed (getf projected :status)))
      (is (eq :finalized (getf projected :last-action)))
      (is (= 3 (getf projected :event-count)))
      (is (eq :completed (getf restored :status)))
      (is (getf restored :restored-p))
      (is (not (getf restored :interrupted-p)))
      (is (not (getf restored :recoverable-p)))
      (is (= 1 (length (getf restored :results)))))
    (let ((crash-log (make-session-log)))
      (dolist (event (ailh-orchestration::coordination-run-extension-events log :run-id "run-durable"))
        (unless (eq :finalized (getf (extension-event-data event) :action))
          (session-log-append
           crash-log
           (make-extension-event
            :kind :coordination-run
            :data (copy-tree (extension-event-data event))))))
      (let ((crashed (restore-coordination-run crash-log "run-durable")))
        (is (eq :interrupted (getf crashed :status)))
        (is (getf crashed :interrupted-p))
        (is (getf crashed :recoverable-p))
        (is (eq :dispatched (getf crashed :last-action)))
        (is (= 2 (getf crashed :event-count)))
        (is (= 1 (length (getf crashed :results))))))
    (let* ((decoded (decode-session-log (encode-session-log log)))
           (state (project-orchestration-state decoded))
           (restored-runs (restore-coordination-runs decoded)))
      (is (some (lambda (entry)
                  (equal "run-durable" (getf entry :run-id)))
                (getf state :coordination-runs)))
      (is (= 1 (length restored-runs)))
      (is (eq :completed (getf (first restored-runs) :status))))))

(test rfc0005-execution-backend-ledger-selection-and-budget-feedback
  (let* ((manager (make-security-manager :name "ledger-selection-manager"))
         (principal-a (make-security-principal :id :a :kind :agent))
         (principal-b (make-security-principal :id :b :kind :agent))
         (cap-a (issue-capability manager :id "cap-a" :subject :a
                                  :resource :work :actions '(:work)))
         (cap-b (issue-capability manager :id "cap-b" :subject :b
                                  :resource :work :actions '(:work)))
         (ledger (make-execution-usage-ledger
                  :limits '(:work (:executions 5 :tokens 100 :tool-calls 10))))
         (service (make-execution-service
                   :name "selection-ledger-service" :security-manager manager
                   :usage-ledger ledger))
         (seen '())
         (backend
           (make-function-execution-backend
            :id :work :operations '(:work)
            :handler
            (lambda (backend request)
              (declare (ignore backend request))
              (list :value :ok
                    :metadata (list :usage '(:tokens 10 :tool-calls 1 :turns 1))))))
         (feedback
           (make-coordination-budget-feedback
            :limits '(:a (:tokens 10 :turns 2) :b (:tokens 20 :turns 2))))
         (budget (make-orchestration-budget
                  :id :ledger-root-budget :max-tokens 30 :max-turns 5))
         (members
           (list (make-agent-group-member :agent-id :a :role :worker)
                 (make-agent-group-member :agent-id :b :role :worker)))
         (strategy (make-sequential-coordination-strategy))
         (context
           (list
            :members members :budget-feedback feedback
            :execution-ledger ledger :budget budget
            :executor
            (lambda (agent task base-context)
              (declare (ignore base-context))
              (push (list agent (getf task :id)) seen)
              (let* ((principal (if (eq agent :a) principal-a principal-b))
                     (token (if (eq agent :a)
                                (capability-id cap-a)
                                (capability-id cap-b)))
                     (request
                       (make-execution-request
                        :operation :work :backend-id :work
                        :principal principal :capability-token token
                        :metadata (list :agent-id agent :session-id "s1")))
                     (result (execute-with-service service request)))
                (list :output (execution-result-value result)
                      :metadata (execution-result-metadata result)))))))
    (execution-service-register-backend service backend)
    (let* ((run (run-coordination-strategy
                 strategy
                 (list (list :id "t1") (list :id "t2"))
                 context))
           (assignments (getf (getf run :plan) :assignments)))
      (is (eq :completed (getf run :status)))
      (is (equal '((:a "t1") (:b "t2")) (reverse seen)))
      (is (equal '(:a :b)
                 (mapcar (lambda (assignment)
                           (getf assignment :agent-id))
                         assignments)))
      (is (= 2 (getf (execution-usage-ledger-backend-usage ledger :work)
                     :executions)))
      (is (= 20 (getf (execution-usage-ledger-backend-usage ledger :work)
                      :tokens)))
      (is (= 2 (getf (execution-usage-ledger-backend-usage ledger :work)
                     :tool-calls)))
      (is (= 10 (getf (execution-usage-ledger-agent-usage ledger :a) :tokens)))
      (is (= 10 (getf (execution-usage-ledger-agent-usage ledger :b) :tokens)))
      (is (= 20 (budget-used budget :tokens)))
      (is (= 2 (budget-used budget :turns)))
      (is (= 2 (budget-used budget :tool-calls)))
      (let* ((snapshot (coordination-budget-feedback-snapshot feedback))
             (a-entry (find :a snapshot
                            :key (lambda (entry) (getf entry :agent-id))))
             (b-entry (find :b snapshot
                            :key (lambda (entry) (getf entry :agent-id)))))
        (is (getf a-entry :exhausted-p))
        (is (= 10 (getf (getf a-entry :used) :tokens)))
        (is (= 1 (getf (getf a-entry :used) :turns)))
        (is (= 1 (getf a-entry :load)))
        (is (not (getf b-entry :exhausted-p)))
        (is (= 10 (getf (getf b-entry :used) :tokens))))
      ;; Ledger synchronization is cursor-based and idempotent.
      (coordination-budget-feedback-sync-execution-ledger
       feedback ledger :a :backend-id :work)
      (let* ((entry (find :a (coordination-budget-feedback-snapshot feedback)
                         :key (lambda (item) (getf item :agent-id)))))
        (is (= 10 (getf (getf entry :used) :tokens)))
        (is (= 1 (getf entry :load))))
      (signals agent-selection-denied
        (run-coordination-strategy
         strategy (list (list :id "t3" :agent-id :a)) context)))
    ;; Coordinator synchronization and reporting use the same ledger feedback.
    (let* ((registry
             (make-agent-descriptor-registry
              :descriptors
              (list (make-agent-descriptor :id :a :capabilities '(:work))
                    (make-agent-descriptor :id :b :capabilities '(:work)))))
           (coordinator
             (make-orchestration-coordinator
              :id :ledger-coordinator :agent-registry registry
              :execution-ledger ledger
              :budget-feedback (make-coordination-budget-feedback)))
           (synced
             (coordinator-sync-execution-ledger
              coordinator :agent-id :a :backend-id :work))
           (entry (find :a (coordination-budget-feedback-snapshot synced)
                        :key (lambda (item) (getf item :agent-id)))))
      (is (= 10 (getf (getf entry :used) :tokens)))
      (let ((report (coordinator-report coordinator)))
        (is (= 2 (getf (getf report :execution-ledger) :record-count)))))
    (close-execution-service service)))
