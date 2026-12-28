(in-package #:ailh-tests)

(in-suite :ailh-agent-protocol)

(defclass rfc-test-loop (ailh-agent:agent-loop)
  ((steps-left :initarg :steps-left :initform 1 :accessor rfc-test-loop-steps-left)
   (wait-on-first :initarg :wait-on-first :initform nil
                  :accessor rfc-test-loop-wait-on-first)
   (step-hook :initarg :step-hook :initform nil
              :accessor rfc-test-loop-step-hook)
   (steps :initform 0 :accessor rfc-test-loop-steps)
   (cancelled-p :initform nil :accessor rfc-test-loop-cancelled-p)
   (finalized-p :initform nil :accessor rfc-test-loop-finalized-p)))

(defmethod ailh-agent-protocol:agent-loop-initialize ((loop rfc-test-loop) run)
  (declare (ignore loop run))
  :mock-initialized)

(defmethod ailh-agent-protocol:agent-loop-step ((loop rfc-test-loop) run)
  (declare (ignore run))
  (incf (rfc-test-loop-steps loop))
  (let ((hook (rfc-test-loop-step-hook loop)))
    (when hook (funcall hook)))
  (cond
    ((rfc-test-loop-cancelled-p loop)
     (list :outcome :cancelled :reason "loop cancelled"))
    ((and (rfc-test-loop-wait-on-first loop)
          (= (rfc-test-loop-steps loop) 1))
     (list :outcome :waiting :wait-reason :approval))
    ((> (rfc-test-loop-steps loop) (rfc-test-loop-steps-left loop))
     (list :outcome :completed :value :mock-done
           :usage (list :tokens 12 :model-invocations 1)))
    (t
     (list :outcome :continue))))

(defmethod ailh-agent-protocol:agent-loop-continue-p ((loop rfc-test-loop)
                                                       run step result)
  (declare (ignore loop run step))
  (getf result :outcome))

(defmethod ailh-agent-protocol:agent-loop-cancel ((loop rfc-test-loop)
                                                   run condition)
  (declare (ignore run condition))
  (setf (rfc-test-loop-cancelled-p loop) t))

(defmethod ailh-agent-protocol:agent-loop-finalize ((loop rfc-test-loop)
                                                     run outcome result)
  (declare (ignore run outcome result))
  (setf (rfc-test-loop-finalized-p loop) t))

(defun rfc-test-registry-with-agent (id &key (capabilities nil)
                                             (execution-policy nil))
  (let* ((registry (ailh-agent-lifecycle:make-agent-registry))
         (definition (ailh-agent-lifecycle:make-agent-definition
                      :id id
                      :name (string-downcase (symbol-name id))
                      :capabilities capabilities
                      :execution-policy execution-policy)))
    (ailh-agent-lifecycle:register-agent-definition registry definition)
    (values registry definition)))

(test rfc-0007-canonical-run-state-machine
  (let ((run (ailh-agent-protocol:make-run :id "run-1" :agent-id :agent-a)))
    (is (eq :created (ailh-agent-protocol:run-state run)))
    (ailh-agent-protocol:transition-run-state run :queued)
    (ailh-agent-protocol:transition-run-state run :starting)
    (ailh-agent-protocol:transition-run-state run :running)
    (ailh-agent-protocol:transition-run-state run :waiting :reason :approval)
    (is (eq :approval (ailh-agent-protocol:run-wait-reason run)))
    (ailh-agent-protocol:transition-run-state run :running)
    (ailh-agent-protocol:transition-run-state run :finalizing)
    (ailh-agent-protocol:transition-run-state run :completed)
    (is (ailh-agent-protocol:run-terminal-state-p :completed))
    (is (equal '(:created :queued :starting :running :waiting :running
                 :finalizing :completed)
               (ailh-agent-protocol:run-state-history run)))
    (signals ailh-agent-protocol:invalid-run-transition
          (ailh-agent-protocol:transition-run-state run :running))
    (let ((bad (ailh-agent-protocol:make-run :id "run-2" :agent-id :agent-a)))
      (signals ailh-agent-protocol:invalid-run-transition
            (ailh-agent-protocol:transition-run-state bad :running)))))

(test rfc-0007-run-manager-lifecycle-limits-and-events
  (multiple-value-bind (registry definition)
      (rfc-test-registry-with-agent :rfc-runner
                                    :execution-policy '(:max-steps 10 :timeout 5))
    (declare (ignore definition))
    (let* ((kernel (ailh-kernel:make-kernel))
           (events nil)
           (loop (make-instance 'rfc-test-loop :steps-left 2))
           (manager (ailh-agent-runtime:make-run-manager
                     :registry registry :agent-loop loop :event-kernel kernel))
           (run (ailh-agent-runtime:run-manager-create-run
                 manager
                 (list :agent-id :rfc-runner
                       :limits '(:max-steps 3)
                       :session-id "session-1"
                       :metadata '(:origin :test)))))
      (is (eq :created (ailh-agent-protocol:run-state run)))
      (is (eq :rfc-runner (ailh-agent-protocol:run-agent-id run)))
      (is (= 3 (ailh-agent-protocol:run-limits-max-steps
                (ailh-agent-protocol:run-limits run))))
      (is (numberp (ailh-agent-protocol:run-limits-timeout
                    (ailh-agent-protocol:run-limits run))))
      (is (typep (ailh-agent-protocol:run-context run) 'ailh-kernel:context))
      (is (typep (ailh-agent-protocol:run-scope run) 'ailh-kernel:scope))
      (is (typep (ailh-agent-protocol:run-cancellation-token run)
                 'ailh-platform:cancellation-token))
      (ailh-kernel:kernel-listen-event
       kernel :run/completed
       (lambda (context) (push (ailh-kernel:runtime-event-type (ailh-kernel:event-context-event context)) events)))
      (ailh-agent-runtime:run-manager-queue-run manager
                                                  (ailh-agent-protocol:run-id run))
      (is (eq :queued
              (ailh-agent-runtime:run-manager-run-status
               manager (ailh-agent-protocol:run-id run))))
      (ailh-agent-runtime:run-manager-start-run manager
                                                  (ailh-agent-protocol:run-id run))
      (is (eq :completed
              (ailh-agent-runtime:run-manager-run-status
               manager (ailh-agent-protocol:run-id run))))
      (is (= 3 (ailh-agent-protocol:run-counters-steps
                (ailh-agent-protocol:run-counters run))))
      (is (= 12 (ailh-agent-protocol:run-counters-tokens
                 (ailh-agent-protocol:run-counters run))))
      (let ((result (ailh-agent-runtime:run-manager-run-result
                     manager (ailh-agent-protocol:run-id run))))
        (is (typep result 'ailh-agent-protocol:run-result))
        (is (eq :completed (ailh-agent-protocol:run-result-outcome result)))
        (is (eq :mock-done (ailh-agent-protocol:run-result-value result)))
        (is (eq result
                (ailh-agent-runtime:run-manager-finalize-run
                 manager (ailh-agent-protocol:run-id run) :completed nil)))
        (signals ailh-agent-protocol:run-already-finalized
              (ailh-agent-runtime:run-manager-finalize-run
               manager (ailh-agent-protocol:run-id run) :failed nil)))
      (is (member :run/completed events))
      (is (ailh-agent-protocol:run-terminal-state-p
           (ailh-agent-protocol:run-state run)))
      (is (ailh-kernel:scope-disposed-p (ailh-agent-protocol:run-scope run)))
      (is (eq :healthy (ailh-agent-runtime:run-manager-health manager))
          "Run manager stays healthy after a normal run finalization."))))

(test rfc-0007-run-manager-suspend-resume-cancel-timeout-and-limit
  (multiple-value-bind (registry definition)
      (rfc-test-registry-with-agent :rfc-controller)
    (declare (ignore definition))
    (let* ((loop (make-instance 'rfc-test-loop :steps-left 1
                                              :wait-on-first t))
           (manager (ailh-agent-runtime:make-run-manager
                     :registry registry :agent-loop loop))
           (run (ailh-agent-runtime:run-manager-create-run
                 manager (list :agent-id :rfc-controller)))
           (run-id (ailh-agent-protocol:run-id run)))
      (ailh-agent-runtime:run-manager-queue-run manager run-id)
      (ailh-agent-runtime:run-manager-start-run manager run-id)
      (is (eq :waiting (ailh-agent-protocol:run-state run)))
      (is (eq :approval (ailh-agent-protocol:run-wait-reason run)))
      (ailh-agent-runtime:run-manager-resume-run manager run-id)
      (is (eq :completed (ailh-agent-protocol:run-state run)))
      ;; Duplicate cancel is idempotent for terminal runs.
      (is (eq run (ailh-agent-runtime:run-manager-cancel-run
                   manager run-id :reason :test)))
      ;; Cancel active waiting run.
      (let* ((loop2 (make-instance 'rfc-test-loop :steps-left 1
                                               :wait-on-first t))
             (manager2 (ailh-agent-runtime:make-run-manager
                        :registry registry :agent-loop loop2))
             (run2 (ailh-agent-runtime:run-manager-create-run
                    manager2 (list :agent-id :rfc-controller)))
             (run2-id (ailh-agent-protocol:run-id run2)))
        (ailh-agent-runtime:run-manager-queue-run manager2 run2-id)
        (ailh-agent-runtime:run-manager-start-run manager2 run2-id)
        (is (eq :waiting (ailh-agent-protocol:run-state run2)))
        (ailh-agent-runtime:run-manager-cancel-run manager2 run2-id
                                                     :reason :user-cancel)
        (is (eq :cancelled (ailh-agent-protocol:run-state run2)))
        (is (eq :cancelled
                (ailh-agent-protocol:run-result-outcome
                 (ailh-agent-runtime:run-manager-run-result manager2 run2-id))))
        (is (ailh-kernel:scope-disposed-p (ailh-agent-protocol:run-scope run2))))
      ;; Step limit violation signals and finalizes failed.
      (let* ((loop3 (make-instance 'rfc-test-loop :steps-left 5))
             (manager3 (ailh-agent-runtime:make-run-manager
                        :registry registry :agent-loop loop3))
             (run3 (ailh-agent-runtime:run-manager-create-run
                    manager3 (list :agent-id :rfc-controller
                                   :limits '(:max-steps 1))))
             (run3-id (ailh-agent-protocol:run-id run3)))
        (ailh-agent-runtime:run-manager-queue-run manager3 run3-id)
        (signals ailh-agent-protocol:run-limit-exceeded
              (ailh-agent-runtime:run-manager-start-run manager3 run3-id))
        (is (eq :failed (ailh-agent-protocol:run-state run3)))
        (is (eq :failed
                (ailh-agent-protocol:run-result-outcome
                 (ailh-agent-runtime:run-manager-run-result manager3 run3-id)))))
      ;; Deadline timeout finalizes :timed-out and signals. Drive it with a
      ;; fake clock because native clocks may be too coarse to observe a
      ;; sub-millisecond timeout across a fast loop.
      (let* ((platform (make-fake-platform :now 100.0d0))
             (clock (ailh-platform:platform-clock platform))
             (loop4 (make-instance 'rfc-test-loop
                                   :steps-left 100
                                   :step-hook (lambda ()
                                                (fake-clock-advance clock 1.0d0)))))
        (with-platform (platform)
          (let* ((manager4 (ailh-agent-runtime:make-run-manager
                            :registry registry :agent-loop loop4))
                 (run4 (ailh-agent-runtime:run-manager-create-run
                        manager4 (list :agent-id :rfc-controller
                                       :limits '(:timeout 0.000001))))
                 (run4-id (ailh-agent-protocol:run-id run4)))
            (ailh-agent-runtime:run-manager-queue-run manager4 run4-id)
            (signals ailh-agent-protocol:run-timed-out
                  (ailh-agent-runtime:run-manager-start-run manager4 run4-id))
            (is (eq :timed-out (ailh-agent-protocol:run-state run4)))
            (is (eq :timed-out
                    (ailh-agent-protocol:run-result-outcome
                     (ailh-agent-runtime:run-manager-run-result
                      manager4 run4-id))))))))))

(test rfc-0009-agent-registry-version-api
  (multiple-value-bind (registry definition)
      (rfc-test-registry-with-agent :versioned-agent)
    (is (eq definition
            (ailh-agent-runtime:get-agent-definition registry :versioned-agent)))
    (signals ailh-agent-lifecycle:agent-definition-not-found
          (ailh-agent-runtime:get-agent-definition registry :missing-agent))
    (is (eq definition
            (ailh-agent-runtime:validate-agent-definition registry definition)))
    (is (eq definition
            (ailh-agent-runtime:register-agent-definition-version
             registry definition)))
    (let ((v2 (ailh-agent-lifecycle:make-agent-definition
               :id :versioned-agent :name "versioned-agent"
               :version "2.0.0" :description "v2")))
      (is (eq v2
              (ailh-agent-runtime:register-agent-definition-version registry v2)))
      (let ((conflict (ailh-agent-lifecycle:make-agent-definition
                       :id :versioned-agent :name "versioned-agent"
                       :version "2.0.0" :description "different")))
        (signals ailh-agent-lifecycle:agent-definition-version-conflict
              (ailh-agent-runtime:register-agent-definition-version
               registry conflict))))))

(test rfc-0009-context-snapshot-assembly-determinism-and-failures
  (let* ((optional (ailh-context:make-context-source
                    :name :optional-memory :kind :memory :priority 20
                    :untrusted-p t
                    :fetcher (lambda (context source)
                               (declare (ignore context source))
                               (error "source offline"))))
         (system (ailh-context:make-context-source
                  :name :system :kind :system-instructions :priority 10
                  :fetcher (lambda (context source)
                             (declare (ignore context source))
                             "system policy")))
         (conversation (ailh-context:make-context-source
                        :name :conversation :kind :conversation :priority 30
                        :fetcher (lambda (context source)
                                   (declare (ignore context source))
                                   (ailh-context:make-context-segment
                                    :source :conversation :kind :conversation
                                    :content "hello historical"))))
         (snapshot (ailh-context:assemble-context-snapshot
                    :id "snap-1" :run-id "run-1" :session-id "session-1"
                    :context-sources (list conversation optional system)
                    :messages nil :tool-definitions nil)))
    (is (ailh-context:context-snapshot-p snapshot))
    (is (ailh-context:context-snapshot-frozen-p snapshot))
    (is (equal '(:system-instructions :conversation)
               (mapcar #'ailh-context:context-segment-kind
                       (ailh-context:context-snapshot-segments snapshot))))
    (is (getf (ailh-context:context-snapshot-provenance snapshot) :warnings)
        "Optional source failure is observable in provenance.")
    (let ((required (ailh-context:make-context-source
                     :name :required-policy :kind :policy :required-p t
                     :fetcher (lambda (context source)
                                (declare (ignore context source))
                                (error "required offline")))))
      (signals ailh-context:context-source-failure
            (ailh-context:assemble-context-snapshot
             :context-sources (list required))))
    (let* ((r1 (ailh-context:assemble-context-snapshot
                :context-sources (list conversation system)))
           (r2 (ailh-context:assemble-context-snapshot
                :context-sources (list system conversation))))
      (is (equal (mapcar #'ailh-context:context-segment-kind
                         (ailh-context:context-snapshot-segments r1))
                 (mapcar #'ailh-context:context-segment-kind
                         (ailh-context:context-snapshot-segments r2))))
      (signals ailh-context:context-window-exceeded
            (ailh-context:enforce-context-window r1 1)))))

(test rfc-0009-define-agent-dsl-expansion-and-policy
  (let ((expansion
          (macroexpand-1 '(ailh-agent-runtime:define-agent research-agent
                           (:description "Research agent")
                           (:instructions "You research.")
                           (:model (:policy :balanced))
                           (:tools search-web read-document)
                           (:skills :web-research)
                           (:context (:history-window 20))
                           (:execution :max-steps 30 :max-tool-calls 20
                                       :timeout 600)
                           (:delegation :max-depth 2 :max-children 3)))))
    (is (consp expansion))
    (is (not (search "RUN-MANAGER" (princ-to-string expansion))))
    (is (not (search "MAKE-AGENT-RUN" (princ-to-string expansion)))))
  (let ((definition
          (eval '(ailh-agent-runtime:define-agent research-agent
                   (:description "Research agent")
                   (:instructions "You research.")
                   (:model (:policy :balanced))
                   (:tools search-web read-document)
                   (:skills :web-research)
                   (:context (:history-window 20))
                   (:execution :max-steps 30 :max-tool-calls 20 :timeout 600)
                   (:delegation :max-depth 2 :max-children 3)))))
    (is (typep definition 'ailh-agent-lifecycle:agent-definition))
    (is (eq 'research-agent (ailh-agent-lifecycle:agent-definition-id definition)))
    (is (string= "Research agent"
                 (ailh-agent-lifecycle:agent-definition-description definition)))
    (is (equal '(:policy :balanced)
               (ailh-agent-lifecycle:agent-definition-model-policy definition)))
    (is (equal '(search-web read-document)
               (ailh-agent-lifecycle:agent-definition-tools definition)))
    (is (= 30 (getf (ailh-agent-lifecycle:agent-definition-execution-policy definition)
                    :max-steps)))
    (is (= 2 (getf (ailh-agent-lifecycle:agent-definition-handoff-policy definition)
                   :max-depth))))
  (let ((policy (eval '(ailh-agent-runtime:define-agent-policy paid-policy
                        (:max-steps 30)
                        (:max-tool-calls 20)
                        (:max-cost 1.0)
                        (:require-tool-approval execute-shell write-file)))))
    (is (= 30 (getf policy :max-steps)))
    (is (= 20 (getf policy :max-tool-calls)))
    (is (= 1.0 (getf policy :max-cost)))
    (is (equal '(execute-shell write-file)
               (getf policy :require-tool-approval))))
  (signals ailh-agent-lifecycle:agent-definition-invalid
        (macroexpand-1 '(ailh-agent-runtime:define-agent bad-agent
                         (:unknown-clause 1)))))

(test rfc-0009-handoff-delegation-boundaries-and-cycle
  (multiple-value-bind (registry parent-def)
      (rfc-test-registry-with-agent :parent-agent
                                    :capabilities '(:read :delegate))
    (declare (ignore parent-def))
    (let ((child (ailh-agent-lifecycle:make-agent-definition
                  :id :child-agent :name "child-agent"
                  :capabilities '(:read))))
      (ailh-agent-lifecycle:register-agent-definition registry child)
      (let* ((loop (make-instance 'rfc-test-loop :steps-left 1))
             (manager (ailh-agent-runtime:make-run-manager
                       :registry registry :agent-loop loop))
             (parent-run (ailh-agent-runtime:run-manager-create-run
                          manager (list :agent-id :parent-agent)))
             (parent-id (ailh-agent-protocol:run-id parent-run)))
        (ailh-agent-runtime:run-manager-queue-run manager parent-id)
        ;; Start parent in waiting mode via explicit suspend after start? Use loop waiting.
        (setf (rfc-test-loop-wait-on-first loop) t)
        (ailh-agent-runtime:run-manager-start-run manager parent-id)
        (is (eq :waiting (ailh-agent-protocol:run-state parent-run)))
        (let ((transfer (ailh-agent-protocol:make-handoff-transfer
                         :id "handoff-1" :type :delegate
                         :parent-run-id parent-id
                         :definition-id :child-agent
                         :task-id :task-1
                         :depth 1)))
          (ailh-agent-runtime:handoff-validate manager transfer)
          (is (eq :validated (ailh-agent-protocol:handoff-transfer-state transfer)))
          (ailh-agent-runtime:handoff-accept manager transfer)
          (is (eq :accepted (ailh-agent-protocol:handoff-transfer-state transfer)))
          (let ((child-run-id (ailh-agent-protocol:handoff-transfer-child-run-id transfer)))
            (is (not (null child-run-id)))
            (is (equal parent-id
                       (ailh-agent-protocol:run-parent-run-id
                        (ailh-agent-runtime:run-manager-get-run manager child-run-id))))
            (ailh-agent-runtime:handoff-start manager transfer)
            (is (eq :completed
                    (ailh-agent-protocol:handoff-transfer-state transfer)))
            (is (eq :completed
                    (ailh-agent-protocol:run-state
                     (ailh-agent-runtime:run-manager-get-run manager child-run-id))))))
        ;; Excessive depth rejected.
        (let ((deep (ailh-agent-protocol:make-handoff-transfer
                     :id "handoff-deep" :type :delegate
                     :parent-run-id parent-id
                     :definition-id :child-agent :depth 99)))
          (signals ailh-agent-protocol:handoff-depth-exceeded
                (ailh-agent-runtime:handoff-validate manager deep)))
        ;; Unauthorized capability rejected.
        (let ((powerful (ailh-agent-lifecycle:make-agent-definition
                         :id :powerful-agent :name "powerful-agent"
                         :capabilities '(:admin))))
          (ailh-agent-lifecycle:register-agent-definition registry powerful)
          (let ((bad (ailh-agent-protocol:make-handoff-transfer
                      :id "handoff-bad" :type :delegate
                      :parent-run-id parent-id
                      :definition-id :powerful-agent :depth 1)))
            (signals ailh-agent-protocol:handoff-acceptance-denied
                  (ailh-agent-runtime:handoff-validate manager bad))))
        ;; Self delegation is rejected as a cycle.
        (let ((cyclic (ailh-agent-protocol:make-handoff-transfer
                       :id "handoff-cycle" :type :delegate
                       :parent-run-id parent-id
                       :definition-id :parent-agent :depth 1)))
          (signals ailh-agent-protocol:handoff-cycle-error
                (ailh-agent-runtime:handoff-validate manager cyclic)))))))


(test rfc-0007-run-manager-core-plugin-service
  (multiple-value-bind (registry definition)
      (rfc-test-registry-with-agent :plugin-runner)
    (declare (ignore definition))
    (let* ((loop (make-instance 'rfc-test-loop :steps-left 1))
           (plugin (ailh-agent-runtime:make-run-manager-core-plugin
                    :id :core/run-manager
                    :agent-registry registry
                    :agent-loop loop)))
      (is (typep plugin 'ailh-agent-runtime:run-manager-core-plugin))
      (signals ailh-agent-runtime:run-manager-unavailable
        (ailh-agent-runtime:make-run-manager-core-plugin :manager 42))
      (signals ailh-agent-runtime:run-manager-unavailable
        (ailh-agent-runtime:make-run-manager-core-plugin :agent-loop 42)))))


(defclass rfc-test-default-runtime ()
  ((run-id :initform nil :accessor rfc-test-default-runtime-run-id)))

(defmethod ailh-agent-protocol:agent-runtime-run ((runtime rfc-test-default-runtime)
                                                  &key max-turns hooks
                                                    cancellation-token initial-turn)
  (declare (ignore runtime max-turns hooks cancellation-token initial-turn))
  :default-loop-ok)

(test rfc-0007-default-agent-loop-contract-and-runtime-builder
  (multiple-value-bind (registry definition)
      (rfc-test-registry-with-agent :default-loop-agent)
    (declare (ignore definition))
    (let* ((loop (ailh-agent:make-default-agent-loop :default-max-turns 2))
           (manager (ailh-agent-runtime:make-run-manager
                     :registry registry :agent-loop loop))
           (run (ailh-agent-runtime:run-manager-create-run
                 manager
                 (list :agent-id :default-loop-agent
                       :runtime-builder
                       (lambda (run)
                         (declare (ignore run))
                         (make-instance 'rfc-test-default-runtime))))))
      (ailh-agent-runtime:run-manager-queue-run manager
                                                (ailh-agent-protocol:run-id run))
      (ailh-agent-runtime:run-manager-start-run manager
                                                (ailh-agent-protocol:run-id run))
      (is (eq :completed (ailh-agent-protocol:run-state run)))
      (is (eq :default-loop-ok
              (ailh-agent-protocol:run-result-value
               (ailh-agent-runtime:run-manager-run-result
                manager (ailh-agent-protocol:run-id run))))))))
