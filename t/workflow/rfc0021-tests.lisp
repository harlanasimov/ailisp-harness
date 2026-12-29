(in-package #:ailh-tests)

(in-suite :ailh-workflow)

(defparameter *rfc0021-simple-flow*
  (ailh-workflow:define-workflow rfc0021-simple-flow
  (:version "1.0.0")
  (:description "RFC-0021 simple executable flow")
  (:metadata (:owner :rfc0021))
  (:budget :max-model-tokens 1000 :max-tool-calls 5)
  (:steps
   (step :prepare
         :type :function
         :handler (lambda (context)
                    (format nil "prepared:~A"
                            (or (getf context :input) ""))))
   (step :count
         :type :function
         :after :prepare
         :output-parser :integer
         :handler (lambda (context)
                    (declare (ignore context))
                    "42")))))

(defparameter *rfc0021-timer-flow*
  (ailh-workflow:define-workflow rfc0021-timer-flow
    (:version "1.0.0")
    (:description "RFC-0021 durable timer wait flow")
    (:steps
     (step :pause-until :type :timer :due-at 50 :output "timer done"))))

(defparameter *rfc0021-plan*
  (ailh-workflow:define-plan rfc0021-plan
  (:goal "Execute RFC-0021 plan")
  (:version 2)
  (:constraints :deadline 1000 :approval-required-p t)
  (:metadata (:plan-owner :rfc0021))
  (:estimated-cost 10)
  (:risk-assessment :low)
  (:steps
   (step :first :type :function :handler (lambda (context)
                                           (declare (ignore context))
                                           "first"))
   (step :second :type :function :after :first
         :handler (lambda (context)
                    (declare (ignore context))
                    "second")))))

(defparameter *rfc0021-activity-template*
  (ailh-workflow:define-activity rfc0021-activity-template
    (:description "Template activity")
    (:retry :max-attempts 3 :backoff :exponential)
    (:metadata :owner :rfc0021)))

(defparameter *rfc0021-approval-policy*
  (ailh-workflow:define-approval-policy rfc0021-approval-policy
    (:expires-after 60)
    (:on-expiry :deny)
    (:bind-to :action-parameters t)))

(defparameter *rfc0021-compensation-policy*
  (ailh-workflow:define-compensation rfc0021-compensation-policy
    (:for :prepare)
    (:retry :max-attempts 2)
    (:on-failure :manual-intervention)))


(defparameter *rfc0021-simple-flow-id*
  (ailh-workflow:workflow-definition-id *rfc0021-simple-flow*))
(defparameter *rfc0021-timer-flow-id*
  (ailh-workflow:workflow-definition-id *rfc0021-timer-flow*))
(defparameter *rfc0021-plan-id*
  (ailh-workflow:plan-id *rfc0021-plan*))

(defun rfc0021-make-service (&key event-sink effect-pipeline task-service
                                  activity-handlers)
  (ailh-workflow:make-workflow-service
   :event-sink event-sink
   :effect-pipeline effect-pipeline
   :task-service task-service
   :activity-handlers activity-handlers))

(defun rfc0021-event-box ()
  (let ((events '()))
    (values (lambda (action data)
              (push (cons action data) events))
            (lambda () events))))

(test rfc0021-dsl-definition-state-and-serialization
  (is (typep *rfc0021-simple-flow* 'ailh-workflow:workflow-definition))
  (is (eq *rfc0021-simple-flow-id*
          (ailh-workflow:workflow-definition-id *rfc0021-simple-flow*)))
  (is (string= "1.0.0"
               (ailh-workflow:workflow-definition-version *rfc0021-simple-flow*)))
  (is (= 2 (length (ailh-workflow:workflow-definition-steps
                    *rfc0021-simple-flow*))))
  (let* ((steps (ailh-workflow:workflow-definition-steps *rfc0021-simple-flow*))
         (count-step (second steps)))
    (is (member :prepare
                (ailh-workflow:step-definition-dependencies count-step)
                :test #'eq))
    (is (eq :integer
            (ailh-workflow:step-definition-output-parser count-step)))
    (is (equal '(:max-model-tokens 1000 :max-tool-calls 5)
               (ailh-workflow:workflow-definition-budget
                *rfc0021-simple-flow*))))
  (let* ((version
           (ailh-workflow:compile-workflow-definition
            *rfc0021-simple-flow*))
         (activity (ailh-workflow:workflow-version-activity version :count)))
    (is (typep version 'ailh-workflow:workflow-version))
    (is (eq *rfc0021-simple-flow-id* (ailh-workflow:workflow-version-id version)))
    (is (not (null activity)))
    (is (member :prepare (ailh-workflow:workflow-activity-depends-on activity)
                :test #'eq))
    (is (stringp (ailh-workflow:workflow-version-content-hash version)))
    (is (string= (ailh-workflow:workflow-version-content-hash version)
                 (ailh-workflow:workflow-version-content-hash
                  (ailh-workflow:compile-workflow-definition
                   *rfc0021-simple-flow*)))))
  (is (eq :activity
          (getf *rfc0021-activity-template* :definition-kind)))
  (is (eq :exponential
          (getf (getf *rfc0021-activity-template* :retry) :backoff)))
  (is (eq :deny (getf *rfc0021-approval-policy* :on-expiry)))
  (is (eq :manual-intervention
          (getf *rfc0021-compensation-policy* :on-failure)))
  (signals ailh-workflow:workflow-dependency-cycle
    (ailh-workflow:make-workflow-definition
     :id :rfc0021-cyclic
     :steps (list
             (ailh-workflow:make-workflow-step-definition
              :id :a :kind :function :dependencies '(:b)
              :handler (lambda (context) (declare (ignore context)) "a"))
             (ailh-workflow:make-workflow-step-definition
              :id :b :kind :function :dependencies '(:a)
              :handler (lambda (context) (declare (ignore context)) "b")))))
  (signals ailh-workflow:workflow-definition-invalid
    (macroexpand-1 '(ailh-workflow:define-workflow rfc0021-invalid-flow
                     (:unknown-clause 1)
                     (:steps (step :a :type :function)))))
  (let ((instance (ailh-workflow:make-workflow-instance
                   :id "state-instance"
                   :definition-id *rfc0021-simple-flow-id*
                   :definition-version "1.0.0")))
    (ailh-workflow:workflow-transition-state instance :validating)
    (is (eq :validating (ailh-workflow:workflow-status instance)))
    (is (= 2 (ailh-workflow:workflow-state-version instance)))
    (is (eq :validating (ailh-workflow:workflow-current-state instance)))
    (signals ailh-workflow:workflow-state-conflict
      (ailh-workflow:workflow-transition-state instance :completed
                                               :expected-version 1))
    (ailh-workflow:workflow-transition-state instance :failed)
    (is (eq :failed (ailh-workflow:workflow-status instance)))))

(test rfc0021-output-parser-retry-policy-and-budget
  (is (equal '(:a 1 :b "two")
             (ailh-workflow:parse-workflow-output
              :json nil "{\"a\":1,\"b\":\"two\"}")))
  (is (equal '(1 2)
             (ailh-workflow:parse-workflow-output :sexp nil "(1 2)")))
  (is (equal '("one" "two")
             (ailh-workflow:parse-workflow-output :lines nil (format nil "one~%~%two"))))
  (is (equal "custom:HELLO"
             (ailh-workflow:parse-workflow-output
              (lambda (activity output)
                (declare (ignore output))
                (format nil "custom:~A"
                        (ailh-workflow:workflow-activity-id activity)))
              (ailh-workflow:make-workflow-activity :id :hello :kind :agent :prompt "hello")
              "ignored")))
  (signals ailh-workflow:invalid-workflow-execution
    (ailh-workflow:parse-workflow-output :sexp nil "(1) (2)"))
  (let* ((policy (ailh-workflow:make-retry-policy
                  :max-attempts 4 :initial-delay 1 :backoff :exponential
                  :max-delay 3 :jitter 0.2 :retryable-errors '(:simple-error)))
         (copy (ailh-workflow:retry-policy-from-data
                (ailh-workflow:retry-policy-data policy))))
    (is (= 1 (ailh-workflow:retry-delay-for-attempt policy 1)))
    (is (= 2 (ailh-workflow:retry-delay-for-attempt policy 2)))
    (is (= 3 (ailh-workflow:retry-delay-for-attempt policy 3)))
    (is (ailh-workflow:retryable-error-p
         policy
         (make-condition 'simple-error :format-control "boom")))
    (is (not (ailh-workflow:retryable-error-p
              policy
              (make-condition 'invalid-workflow-execution
                              :reason "not retryable"))))
    (is (= 4 (ailh-workflow:retry-max-attempts copy))))
  (let ((budget (ailh-workflow:make-workflow-budget
                 :id :rfc0021-budget :max-model-tokens 10 :max-tool-calls 2
                 :max-model-cost 5)))
    (ailh-workflow:charge-workflow-budget budget :tokens :amount 4)
    (ailh-workflow:charge-workflow-budget budget :model-cost :amount 2.5)
    (is (= 4 (getf (ailh-workflow:budget-current-usage budget) :tokens)))
    (is (= 2.5 (getf (ailh-workflow:budget-current-usage budget) :model-cost)))
    (signals ailh-orchestration:orchestration-budget-exceeded
      (ailh-workflow:charge-workflow-budget budget :tokens :amount 7))
    (signals ailh-orchestration:orchestration-budget-exceeded
      (ailh-workflow:charge-workflow-budget budget :model-cost :amount 3))
    (is (not (ailh-workflow:workflow-budget-exceeded-p budget)))))

(test rfc0021-planning-validation-risk-compiler-and-approval
  (let* ((plan *rfc0021-plan*)
         (validator (ailh-workflow:make-plan-validator)))
    (is (typep plan 'ailh-workflow:execution-plan))
    (is (eq :draft (ailh-workflow:plan-status plan)))
    (is (eq :validated
            (progn (ailh-workflow:validate-plan validator plan nil)
                   (ailh-workflow:plan-status plan))))
    (is (eq :high (ailh-workflow:assess-plan-risk validator plan nil)))
    (let ((optimized (ailh-workflow:optimize-plan
                      (ailh-workflow:make-plan-optimizer) plan nil)))
      (is (eq :optimized (ailh-workflow:plan-status optimized)))
      (is (equal '(:first :second)
                 (mapcar #'ailh-workflow:step-definition-id
                         (ailh-workflow:plan-steps optimized))))
      (is (getf (ailh-workflow:plan-metadata optimized) :optimized-p)))
    (let ((approved (ailh-workflow:approve-plan
                     (ailh-workflow:make-plan-approval-manager)
                     plan (list :approval-hook
                                (lambda (info)
                                  (declare (ignore info))
                                  (values t "approved"))))))
      (is (eq :approved (ailh-workflow:plan-status approved))))
    (let ((compiled (ailh-workflow:compile-plan
                     (ailh-workflow:make-plan-compiler) plan)))
      (is (typep compiled 'ailh-workflow:workflow-version))
      (is (eq *rfc0021-plan-id* (ailh-workflow:workflow-version-id compiled)))
      (is (equal '(:first :second)
                 (mapcar #'ailh-workflow:workflow-activity-id
                         (ailh-workflow:workflow-version-activities compiled)))))
    (let ((roundtrip
            (ailh-workflow:execution-plan-from-data
             (ailh-workflow:plan-data *rfc0021-plan*))))
      (is (eq (ailh-workflow:plan-id *rfc0021-plan*)
              (ailh-workflow:plan-id roundtrip)))
      (is (= 2 (length (ailh-workflow:plan-steps roundtrip)))))
    (let ((plan-to-deny
            (ailh-workflow:make-execution-plan
             :id :rfc0021-denied-plan
             :goal "Denied plan"
             :constraints '(:approval-required-p t)
             :steps (list (ailh-workflow:make-workflow-step-definition
                           :id :one :kind :function
                           :handler (lambda (context)
                                      (declare (ignore context))
                                      "one"))))))
      (signals ailh-workflow:workflow-approval-denied
        (ailh-workflow:approve-plan
         (ailh-workflow:make-plan-approval-manager)
         plan-to-deny
         (list :approval-hook
               (lambda (info)
                 (declare (ignore info))
                 (values nil "risk too high"))))))))

(test rfc0021-service-lifecycle-events-and-idempotency
  (multiple-value-bind (sink events) (rfc0021-event-box)
    (let* ((service (rfc0021-make-service :event-sink sink))
           (definition *rfc0021-simple-flow*))
      (ailh-workflow:workflow-register-definition service definition)
      (let* ((instance (ailh-workflow:workflow-create-instance
                        service *rfc0021-simple-flow-id* "hello"
                        (list :run-id "rfc0021-simple-run"
                              :principal "tester")))
             (started (ailh-workflow:workflow-start
                       service "rfc0021-simple-run" nil)))
        (is (eq started instance))
        (is (eq :completed (ailh-workflow:workflow-status instance)))
        (is (string= "42" (ailh-workflow:workflow-output instance)))
        (is (string= "42"
                     (ailh-workflow:workflow-version-run-result-final-output
                      (ailh-workflow:workflow-instance-result instance))))
        (let ((prepare (ailh-workflow:workflow-step-instance instance :prepare))
              (count (ailh-workflow:workflow-step-instance instance :count)))
          (is (eq :completed (ailh-workflow:step-instance-status prepare)))
          (is (eq :completed (ailh-workflow:step-instance-status count)))
          (is (string= "prepared:hello"
                       (ailh-workflow:step-instance-output prepare)))
          (is (string= "42" (ailh-workflow:step-instance-output count))))
        (let ((actions (mapcar #'car (funcall events))))
          (is (member :workflow/created actions :test #'eq))
          (is (member :workflow/started actions :test #'eq))
          (is (member :workflow/step-completed actions :test #'eq))
          (is (member :workflow/completed actions :test #'eq)))
        (is (eq :healthy (ailh-workflow:workflow-service-health service)))
        (is (getf (ailh-workflow:workflow-service-report service)
                  :instance-count))))
    (let* ((service (rfc0021-make-service))
           (calls 0)
           (activity (ailh-workflow:make-workflow-activity
                      :id :idempotent-op :kind :function
                      :handler (lambda (context)
                                 (declare (ignore context))
                                 (incf calls)
                                 "idempotent-value")
                      :runtime-workflow-id "idem-workflow"
                      :runtime-step-id :idempotent-op)))
      (let ((first (ailh-workflow:workflow-execute-activity
                    service activity (list :input "payload")))
            (second (ailh-workflow:workflow-execute-activity
                     service activity (list :input "payload"))))
        (is (eq :completed
                (ailh-workflow:workflow-activity-result-status first)))
        (is (string= "idempotent-value"
                     (ailh-workflow:workflow-activity-result-output first)))
        (is (= 1 calls))
        (is (string= "idempotent-value"
                     (ailh-workflow:workflow-activity-result-output second)))))))

(test rfc0021-activity-effect-policy-denial-and-task-adaptation
  (let* ((calls 0)
         (pipeline (ailh-kernel:make-effect-pipeline
                    :policy-checker
                    (lambda (effect context)
                      (declare (ignore context))
                      (if (eq (ailh-kernel:effect-type effect)
                              ailh-workflow:+workflow-activity-dispatch-effect-type+)
                          (values nil "workflow activity denied by policy")
                          (values t nil)))))
         (service (rfc0021-make-service :effect-pipeline pipeline))
         (activity (ailh-workflow:make-workflow-activity
                    :id :denied-op :kind :function
                    :handler (lambda (context)
                               (declare (ignore context))
                               (incf calls)
                               "should-not-run")
                    :runtime-workflow-id "denied-workflow"
                    :runtime-step-id :denied-op)))
    (let ((result (ailh-workflow:workflow-execute-activity service activity nil)))
      (is (eq :denied
              (ailh-workflow:workflow-activity-result-status result)))
      (is (zerop calls))
      (is (not (null (ailh-workflow:workflow-service-activity-effect-handler
                      service))))))
  (let* ((task-service (ailh-task:make-task-service))
         (service (rfc0021-make-service :task-service task-service)))
    (ailh-workflow:workflow-register-definition service *rfc0021-simple-flow*)
    (let ((instance (ailh-workflow:workflow-create-instance
                     service *rfc0021-simple-flow-id* "task input"
                     (list :run-id "task-adapted-run"
                           :principal "tester"))))
      (ailh-workflow:workflow-start service "task-adapted-run" nil)
      (is (eq :completed (ailh-workflow:workflow-status instance)))
      (let* ((tasks (ailh-task:task-store-list
                     (ailh-task:task-service-store task-service)))
             (completed (remove-if-not (lambda (task)
                                         (eq :completed
                                             (ailh-task:task-state task)))
                                       tasks)))
        (is (= 3 (length tasks)))
        (is (= 3 (length completed)))))))

(test rfc0021-approvals-binding-expiry-and-human-tasks
  (let* ((manager (ailh-workflow:make-approval-manager))
         (workflow (list :workflow-id "approval-workflow"
                         :definition-version "1.0.0"))
         (request (ailh-workflow:create-approval-request
                   manager workflow :deploy
                   (list :summary "Deploy release"
                         :parameters '(:target "prod")
                         :target-resource "cluster/prod"
                         :principal-id "alice"
                         :capability-scope '(:deploy)
                         :requested-by "alice"
                         :approver-policy '(:role :release-manager)
                         :expires-at 1000)))
         (matching-context
           (list :workflow-id "approval-workflow"
                 :step-id :deploy
                 :definition-version "1.0.0"
                 :action-parameters '(:target "prod")
                 :target-resource "cluster/prod"
                 :principal-id "alice"
                 :capability-scope '(:deploy)
                 :action-summary "Deploy release")))
    (is (eq :pending (ailh-workflow:approval-status request)))
    (signals ailh-workflow:workflow-approval-denied
      (ailh-workflow:validate-approval manager request matching-context))
    (ailh-workflow:approve-request
     manager request "release-manager"
     (list :decision :approve :reason "looks good" :now 10
           :action-context matching-context))
    (is (eq :approved (ailh-workflow:approval-status request)))
    (is (eq request
            (ailh-workflow:validate-approval
             manager request (append matching-context (list :now 20)))))
    (signals ailh-workflow:workflow-approval-denied
      (ailh-workflow:validate-approval
       manager request
       (append (list :workflow-id "approval-workflow"
                     :step-id :deploy
                     :definition-version "1.0.0"
                     :action-parameters '(:target "staging")
                     :target-resource "cluster/prod"
                     :principal-id "alice"
                     :capability-scope '(:deploy)
                     :action-summary "Deploy release"
                     :now 20)
               nil)))
    (let ((roundtrip
            (ailh-workflow:approval-request-from-data
             (ailh-workflow:approval-request-data request))))
      (is (equal (ailh-workflow:approval-id request)
               (ailh-workflow:approval-id roundtrip)))
      (is (string= (ailh-workflow:approval-action-hash request)
                   (ailh-workflow:approval-action-hash roundtrip))))
    (let ((expired (ailh-workflow:create-approval-request
                    manager workflow :expire-op
                    (list :summary "Will expire" :expires-at 5))))
      (signals ailh-workflow:workflow-approval-expired
        (ailh-workflow:approve-request
         manager expired "reviewer"
         (list :decision :approve :now 10)))
      (is (eq :expired (ailh-workflow:approval-status expired)))))
  (let* ((task (ailh-workflow:make-human-task
                :id "human-1" :workflow-id "human-workflow" :step-id :review
                :assignment "reviewer" :priority 2))
         (running (ailh-workflow:transition-human-task task :in-progress)))
    (is (eq :in-progress (ailh-workflow:human-task-status running)))
    (let ((completed (ailh-workflow:transition-human-task
                      running :completed :result '(:approved t))))
      (is (eq :completed (ailh-workflow:human-task-status completed)))
      (is (equal '(:approved t) (ailh-workflow:human-task-result completed))))))

(test rfc0021-timers-signals-leases-and-checkpoints
  (let ((timers (ailh-workflow:make-workflow-timer-service)))
    (let ((first (ailh-workflow:schedule-workflow-timer
                  timers :id "timer-1" :workflow-id "timer-flow"
                  :step-id :wait :due-at 10))
          (second (ailh-workflow:schedule-workflow-timer
                   timers :id "timer-2" :workflow-id "timer-flow"
                   :step-id :later :due-at 20)))
      (is (eq :pending (ailh-workflow:timer-status first)))
      (is (= 1 (length (ailh-workflow:fire-due-workflow-timers timers 15))))
      (is (eq :fired (ailh-workflow:timer-status first)))
      (is (eq :pending (ailh-workflow:timer-status second)))
      (is (null (ailh-workflow:fire-due-workflow-timers timers 15)))
      (is (eq :cancelled
              (ailh-workflow:timer-status
               (ailh-workflow:cancel-workflow-timer timers "timer-2"))))
      (is (eq :cancelled
              (ailh-workflow:timer-status
               (ailh-workflow:workflow-timer-find timers "timer-2"))))))
  (let ((signals (ailh-workflow:make-workflow-signal-service)))
    (let ((first (ailh-workflow:deliver-workflow-signal
                  signals :id "signal-instance-1" :workflow-id "signal-flow"
                  :signal-name :go :payload '(:ok t)
                  :source :test :idempotency-key "key-1"))
          (duplicate (ailh-workflow:deliver-workflow-signal
                      signals :workflow-id "signal-flow"
                      :signal-name :go :payload '(:ok nil)
                      :source :test :idempotency-key "key-1")))
      (is (eq :received (ailh-workflow:signal-status first)))
      (is (equal (ailh-workflow:signal-id first)
                   (ailh-workflow:signal-id duplicate)))
      (is (eq :duplicate (ailh-workflow:signal-status duplicate)))
      (is (= 1 (length (ailh-workflow:workflow-signals
                        signals :workflow-id "signal-flow"))))
      (is (eq :processed
              (ailh-workflow:signal-status
               (ailh-workflow:process-workflow-signal
                signals first
                :payload-validator (lambda (payload)
                                     (eq t (getf payload :ok)))))))
      (let ((bad (ailh-workflow:deliver-workflow-signal
                  signals :workflow-id "signal-flow" :signal-name :bad
                  :payload '(:ok nil) :source :test
                  :idempotency-key "key-2")))
        (signals ailh-workflow:workflow-signal-invalid
          (ailh-workflow:process-workflow-signal
           signals bad
           :payload-validator (lambda (payload)
                                (declare (ignore payload))
                                nil))))))
  (let* ((store (ailh-workflow:make-workflow-step-lease-store))
         (lease (ailh-workflow:acquire-workflow-step-lease
                 store "lease-flow" :step "owner-a" :ttl 10 :now 0)))
    (is (= 1 (ailh-workflow:workflow-step-lease-epoch lease)))
    (signals ailh-workflow:workflow-lease-lost
      (ailh-workflow:acquire-workflow-step-lease
       store "lease-flow" :step "owner-b" :ttl 10 :now 5))
    (let* ((renewed (ailh-workflow:renew-workflow-step-lease
                     store lease :ttl 20 :now 5))
           (after-expiry
             (ailh-workflow:acquire-workflow-step-lease
              store "lease-flow" :step "owner-b" :ttl 5 :now 30)))
      (is (= 25 (ailh-workflow:workflow-step-lease-expires-at renewed)))
      (is (= 2 (ailh-workflow:workflow-step-lease-epoch after-expiry)))
      (signals ailh-workflow:workflow-lease-lost
        (ailh-workflow:validate-workflow-step-lease
         store lease :now 30))
      (is (eq after-expiry
              (ailh-workflow:validate-workflow-step-lease
               store after-expiry :now 31)))
      (is (eq t (ailh-workflow:release-workflow-step-lease
                 store "lease-flow" :step "owner-b")))))
  (let* ((service (rfc0021-make-service))
         (instance (progn
                     (ailh-workflow:workflow-register-definition
                      service *rfc0021-simple-flow*)
                     (let ((instance (ailh-workflow:workflow-create-instance
                                      service *rfc0021-simple-flow-id* "checkpoint input"
                                      (list :run-id "checkpoint-run"))))
                       (ailh-workflow:workflow-start service "checkpoint-run" nil)
                       instance)))
         (checkpoint (ailh-workflow:create-workflow-checkpoint
                      service instance :metadata '(:reason :test)))
         (restored (ailh-workflow:restore-workflow-checkpoint checkpoint)))
    (is (string= "checkpoint-run" (ailh-workflow:checkpoint-workflow-id checkpoint)))
    (is (= 1 (ailh-workflow:checkpoint-sequence checkpoint)))
    (is (eq :completed (ailh-workflow:workflow-status restored)))
    (is (string= "42" (ailh-workflow:workflow-output restored)))
    (is (= 2 (length (ailh-workflow:workflow-step-instances restored))))
    (let ((roundtrip
            (ailh-workflow:workflow-checkpoint-from-data
             (ailh-workflow:workflow-checkpoint-data checkpoint))))
      (is (string= (ailh-workflow:checkpoint-id checkpoint)
                   (ailh-workflow:checkpoint-id roundtrip))))))

(test rfc0021-waiting-classification-recovery-and-plan-revision
  (multiple-value-bind (sink events) (rfc0021-event-box)
    (let* ((service (rfc0021-make-service :event-sink sink)))
      (ailh-workflow:workflow-register-definition service *rfc0021-timer-flow*)
      (let ((instance (ailh-workflow:workflow-create-instance
                       service *rfc0021-timer-flow-id* nil
                       (list :run-id "timer-wait-run" :now 10))))
        (ailh-workflow:workflow-start
         service "timer-wait-run" (list :now 10))
        (is (eq :waiting (ailh-workflow:workflow-status instance)))
        (is (eq :timer (ailh-workflow:workflow-waiting-kind instance)))
        (is (= 50 (ailh-workflow:workflow-resume-at instance)))
        (is (eq :wait-for-signal
                (ailh-workflow:workflow-classify-recovery
                 service instance (list :now 10))))
        (let ((recovery (ailh-workflow:workflow-recover
                         service "timer-wait-run" (list :now 10))))
          (is (eq :wait-for-signal (getf recovery :decision)))
          (is (eq :waiting (ailh-workflow:workflow-status instance))))
        (let ((actions (mapcar #'car (funcall events))))
          (is (member :workflow/recovery-started actions :test #'eq))
          (is (member :workflow/recovery-completed actions :test #'eq))))
      (let* ((plan-to-revise
               (ailh-workflow:make-execution-plan
                :id *rfc0021-timer-flow-id*
                :goal "Revised timer flow"
                :version 3
                :steps (list (ailh-workflow:make-workflow-step-definition
                              :id :new-step :kind :function
                              :handler (lambda (context)
                                         (declare (ignore context))
                                         "revised")))))
             (revision (ailh-workflow:revise-workflow-plan
                        service *rfc0021-timer-flow-id* plan-to-revise)))
        (is (typep revision 'ailh-workflow:plan-revision))
        (is (eq :active (ailh-workflow:plan-revision-status revision)))
        (is (not (null (ailh-workflow:workflow-version-find
                        (ailh-workflow:workflow-service-version-registry service)
                        *rfc0021-timer-flow-id* :version "3"))))))))
