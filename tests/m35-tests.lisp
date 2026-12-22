(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.m35)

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
                  workflow :input "input" :event-log log :run-id "dag-run")))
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
         (result (run-workflow-version workflow :event-log log :run-id "retry-run")))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (string= "recovered" (workflow-version-run-result-final-output result)))
    (is (= 3 counter))
    (is (= 3 (workflow-activity-result-attempts
              (first (workflow-version-run-result-activity-results result)))))
    (let ((events (workflow-version-extension-events log :run-id "retry-run")))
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
         (result (run-workflow-version workflow :event-log log :run-id "nr-run")))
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
         (result (run-workflow-version workflow :event-log log :run-id "timeout-run")))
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
         (result (run-workflow-version workflow :run-id "comp-run")))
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
                                        :run-id "budget-run" :budget budget)))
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
         (result (run-workflow-version workflow :run-id "parallel-run")))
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
         (result (run-workflow-version workflow :event-log log :run-id "cancel-run")))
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
                                        :now 90)))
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
                                           :event-log log :now 99)))
      (is (eq :waiting (workflow-version-run-result-stop-reason still))))
    (let ((done (resume-workflow-version workflow :run-id "timer-run"
                                          :event-log log :now 100)))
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
         (waiting (run-workflow-version workflow :event-log log :run-id "signal-run")))
    (is (eq :waiting (workflow-version-run-result-stop-reason waiting)))
    (is (eq :signal (workflow-version-run-result-waiting-kind waiting)))
    (is (eq :go (workflow-version-run-result-waiting-for waiting)))
    (is (null (workflow-version-signal-payload log "signal-run" :go)))
    (workflow-version-signal log "signal-run" :go "payload-1")
    (is (string= "payload-1"
                 (workflow-version-signal-payload log "signal-run" :go)))
    (let ((done (resume-workflow-version workflow :run-id "signal-run"
                                          :event-log log)))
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
                                        :run-id "approval-run")))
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
                                          :event-log log)))
      (is (eq :completed (workflow-version-run-result-stop-reason done)))
      (is (string= "ship it" (workflow-version-run-result-final-output done)))
      (let ((state (project-workflow-version-run log "approval-run")))
        (is (eq :completed (getf state :status)))
        (is (equal (project-workflow-version-run log "approval-run")
                   (project-workflow-version-run
                    (decode-session-log (encode-session-log log))
                    "approval-run")))))
    (signals invalid-workflow-execution
      (resume-workflow-version workflow :run-id "approval-run" :event-log log)))
  (let* ((log (make-session-log))
         (workflow
           (make-workflow-version
            :id :approval-denied :version "1.0.0"
            :activities
            (list (make-workflow-activity
                   :id :gate :kind :approval :approval-id :release))))
         (waiting (run-workflow-version workflow :event-log log
                                        :run-id "deny-run")))
    (declare (ignore waiting))
    (workflow-version-decide log "deny-run" :release nil :reason "no go")
    (let ((result (resume-workflow-version workflow :run-id "deny-run"
                                           :event-log log)))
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
                                   (values t "hook ok")))))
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
    (run-workflow-version v1 :event-log log :run-id "pin-run")
    (signals workflow-version-mismatch
      (resume-workflow-version v2 :run-id "pin-run" :event-log log))
    (signals workflow-version-mismatch
      (resume-workflow-version v1b :run-id "pin-run" :event-log log))
    (workflow-version-signal log "pin-run" :go "ok")
    (is (eq :completed
            (workflow-version-run-result-stop-reason
             (resume-workflow-version v1 :run-id "pin-run" :event-log log)))))
  (signals invalid-workflow-execution
    (resume-workflow-version
     (make-workflow-version
      :id :missing :version "1.0.0"
      :activities (list (make-workflow-activity
                         :id :a :kind :handler :handler #'identity)))
     :run-id "missing-run" :event-log (make-session-log))))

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
    (is (eq :created (task-state created)))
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
      (is (eq :queued (task-state queued)))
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
                      (is (eq :completed (task-result-status (task-result completed))))
                      (is (equal (list :answer 42)
                                 (task-result-content (task-result completed))))
                      (is (equal (list "report.txt")
                                 (task-result-artifacts (task-result completed))))
                      (is (equal (list :source :test)
                                 (task-result-metadata (task-result completed))))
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
                                 (and (typep event '<extension-event>)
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
        (is (typep (task-result task) '<task-result>))
        (is (equal (list :processed "rfc-ok")
                   (task-result-content (task-result task))))))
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
