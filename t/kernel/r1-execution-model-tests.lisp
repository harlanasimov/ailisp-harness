(in-package #:ailh-tests)

(in-suite :ailh-kernel-v2)

;;; R1a — Fiber / Supervisor / Cancellation

(test r1-kernel-starts-and-stops-without-business-plugins
  (let ((kernel (make-kernel)))
    (is (eq :created (kernel-state kernel)))
    (is (null (kernel-plugins kernel)))
    (is (typep (kernel-fiber-supervisor kernel) 'fiber-supervisor))
    (is (typep (kernel-effect-pipeline kernel) 'effect-pipeline))
    (is (eq kernel (kernel-start kernel)))
    (is (kernel-running-p kernel))
    (is (eq kernel (kernel-stop kernel)))
    (is (eq :stopped (kernel-state kernel)))))

(test r1-fiber-parent-child-context-scope-cancellation-and-cleanup
  (with-platform ((make-fake-platform))
    (let* ((cleanup-log '())
           (supervisor (make-fiber-supervisor :id :fiber-test-supervisor))
           (parent (make-fiber
                    :id "fiber-parent"
                    :name "parent"
                    :supervisor supervisor
                    :metadata (list :role :parent)
                    :function (lambda ()
                                (let* ((self (current-fiber))
                                       (ctx (fiber-context self))
                                       (scope (fiber-scope self)))
                                  (is (string= "fiber-parent" (fiber-id self)))
                                  (is (eq scope (context-active-scope ctx)))
                                  (scope-register-cleanup
                                   scope (lambda () (push :parent-cleanup cleanup-log))))
                                :parent-result)))
           (child-context (make-context :parent (fiber-context parent)
                                        :trace-id "child-trace"))
           (child (make-fiber
                   :parent parent
                   :id "fiber-child"
                   :context child-context
                   :metadata (list :role :child)
                   :function (lambda ()
                               (let* ((self (current-fiber))
                                      (scope (fiber-scope self)))
                                 (is (string= "fiber-child" (fiber-id self)))
                                 (scope-register-cleanup
                                  scope (lambda () (push :child-cleanup cleanup-log))))
                               :child-result))))
      (is (eq parent (fiber-parent child)))
      (is (equal (list child) (fiber-children parent)))
      (is (eq supervisor (fiber-supervisor child)))
      (is (string= "fiber-parent" (context-execution-id (fiber-context parent))))
      (is (string= "child-trace" (context-trace-id (fiber-context child))))
      (is (string= "fiber-child" (context-execution-id (fiber-context child))))
      (is (eq (fiber-scope parent)
              (scope-parent (fiber-scope child))))
      (is (eq (fiber-scope child)
              (context-active-scope (fiber-context child))))
      (is (stringp (scope-id (fiber-scope child))))
      (let ((metadata (fiber-execution-metadata child)))
        (is (string= "fiber-child" (getf metadata :fiber-id)))
        (is (string= "fiber-parent" (getf metadata :parent-id)))
        (is (eq :fiber-test-supervisor (getf metadata :supervisor-id)))
        (is (string= "fiber-child" (getf metadata :execution-id)))
        (is (string= "child-trace" (getf metadata :trace-id)))
        (is (equal '(:role :child) (getf metadata :metadata))))
      (is (eq child (fiber-start child)))
      (is (eq :child-result (fiber-join child)))
      (is (fiber-completed-p child))
      (is (null (fiber-condition child)))
      (is (scope-disposed-p (fiber-scope child)))
      (is (equal '(:child-cleanup) cleanup-log))
      (is (eq parent (fiber-start parent)))
      (is (eq :parent-result (fiber-join parent)))
      (is (scope-disposed-p (fiber-scope parent)))
      (is (equal '(:parent-cleanup :child-cleanup) cleanup-log))
      (is (null (fiber-supervisor-failures supervisor))))))

(test r1-fiber-failure-reports-to-supervisor
  (with-platform ((make-fake-platform))
    (let* ((reports '())
           (supervisor (make-fiber-supervisor
                        :id :failing-supervisor
                        :on-failure (lambda (report) (push report reports))))
           (fiber (make-fiber
                   :id "failing-fiber"
                   :supervisor supervisor
                   :function (lambda () (error "synthetic fiber failure")))))
      (is (eq fiber (fiber-start fiber)))
      (is (eq :failed (fiber-status fiber)))
      (is (fiber-failed-p fiber))
      (is (typep (fiber-condition fiber) 'simple-error))
      (signals simple-error (fiber-join fiber))
      (is (null (fiber-join fiber :signal-errors nil)))
      (is (= 1 (length reports)))
      (is (string= "failing-fiber" (getf (first reports) :fiber-id)))
      (is (typep (getf (first reports) :condition) 'simple-error))
      (is (= 1 (length (fiber-supervisor-failures supervisor))))
      (fiber-supervisor-clear-failures supervisor)
      (is (null (fiber-supervisor-failures supervisor))))))

(test r1-fiber-cancellation-propagates-to-children
  (with-platform ((make-fake-platform))
    (let* ((supervisor (make-fiber-supervisor :id :cancel-supervisor))
           (parent (make-fiber
                    :id "cancel-parent"
                    :supervisor supervisor
                    :function (lambda () :never-started)))
           (child (make-fiber :parent parent
                              :id "cancel-child"
                              :function (lambda () :never-started))))
      (is (not (fiber-cancelled-p parent)))
      (is (not (fiber-cancelled-p child)))
      (is (eq parent (fiber-cancel parent "stop tree")))
      (is (fiber-cancelled-p parent))
      (is (fiber-cancelled-p child))
      (is (string= "stop tree"
                   (cancellation-token-reason
                    (fiber-cancellation-token child))))
      (is (eq :cancelled (fiber-status parent)))
      (is (eq :cancelled (fiber-status child)))
      (signals fiber-cancelled (fiber-join parent))
      (is (null (fiber-join child :signal-errors nil)))
      (is (scope-disposed-p (fiber-scope parent)))
      (is (scope-disposed-p (fiber-scope child))))))

(test r1-native-fiber-cancellation-in-flight
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((supervisor (make-fiber-supervisor :id :native-cancel-supervisor))
               (fiber (make-fiber
                       :id "native-fiber"
                       :supervisor supervisor
                       :function (lambda ()
                                   (loop while (not (fiber-cancelled-p
                                                     (current-fiber)))
                                         do (platform-sleep 0.01))
                                   :finished))))
          (fiber-start fiber)
          (platform-sleep 0.05)
          (fiber-cancel fiber "native cancel")
          (fiber-join fiber :timeout 2 :signal-errors nil)
          (is (fiber-cancelled-p fiber))
          (is (eq :cancelled (fiber-status fiber)))
          (is (null (fiber-supervisor-failures supervisor))))))))

(test r1-platform-fiber-default-implementation
  (let ((platform (make-fake-platform)))
    (with-platform (platform)
      (let* ((completed nil)
             (fiber (make-platform-fiber
                     platform
                     (lambda () :platform-result)
                     :id "platform-fiber-test"
                     :on-complete (lambda (fiber status result error)
                                    (declare (ignore fiber error))
                                    (setf completed (list status result))))))
        (is (eq :created (platform-fiber-status fiber)))
        (platform-fiber-start fiber)
        (is (eq :completed (platform-fiber-status fiber)))
        (is (eq :platform-result (platform-fiber-result fiber)))
        (is (equal '(:completed :platform-result) completed))
        (is (null (platform-fiber-error fiber)))))))

;;; R1b — Scope resources, cancellation, deterministic cleanup

(test r1-scope-identity-status-cancellation-and-cleanup-failures
  (let* ((root (make-scope :name :r1-root))
         (child (scope-child root :name :r1-child))
         (grandchild (scope-child child :name :r1-grandchild))
         (log '()))
    (is (stringp (scope-id root)))
    (is (not (string= (scope-id root) (scope-id child))))
    (is (eq :active (scope-status root)))
    (is (eq :active (scope-status child)))
    (is (not (scope-cancelled-p root)))
    (is (eq root (scope-cancel root "scope cancel")))
    (is (scope-cancelled-p root))
    (is (scope-cancelled-p child))
    (is (scope-cancelled-p grandchild))
    (is (string= "scope cancel"
                 (cancellation-token-reason
                  (scope-cancellation-token grandchild))))
    (scope-register-cleanup child (lambda () (push :child-first log)))
    (scope-register-cleanup child (lambda ()
                                  (push :child-failing log)
                                  (error "cleanup failed")))
    (scope-register-cleanup child (lambda () (push :child-last log)))
    (scope-register-cleanup grandchild (lambda () (push :grandchild log)))
    (let ((errors (scope-dispose root :signal-errors nil)))
      (is (= 1 (length errors)))
      (is (typep (getf (first errors) :resource) 'scope-resource))
      (is (typep (getf (first errors) :condition) 'simple-error))
      (is (equal '(:grandchild :child-last :child-failing :child-first)
                 (reverse log))))
    (is (eq :closed (scope-status root)))
    (is (eq :closed (scope-status child)))
    (is (eq :closed (scope-status grandchild)))
    (is (scope-disposed-p root))
    (is (null (scope-owned-resources child :include-disposed nil)))))

;;; R1c — Controlled Effect pipeline

(test r1-effect-construction-handler-pipeline-and-audit
  (with-platform ((make-fake-platform))
    (let* ((handler-calls 0)
           (audit-sink-records '())
           (context (make-context :runtime-id "runtime-effect"
                                  :execution-id "exec-effect"
                                  :trace-id "trace-effect"
                                  :correlation-id "corr-effect"))
           (pipeline (make-effect-pipeline
                      :authorization-checker
                      (lambda (effect context)
                        (declare (ignore effect context))
                        (values t nil))
                      :audit-sink (lambda (record)
                                    (push record audit-sink-records))))
           (handler (make-effect-handler
                     :r1/echo
                     (lambda (effect context)
                       (incf handler-calls)
                       (list :payload (effect-payload effect)
                             :context-id (context-id context)))))
           (effect (make-effect :r1/echo
                                :payload '(:value 42)
                                :context context
                                :scope (context-active-scope context)
                                :metadata '(:actor :test))))
      (effect-pipeline-register-handler pipeline handler)
      (is (= 0 handler-calls) "constructing an Effect must not execute it")
      (is (eq handler (effect-pipeline-handler pipeline :r1/echo)))
      (is (= 1 (length (effect-pipeline-handlers pipeline))))
      (let* ((result (submit-effect pipeline effect))
             (record (effect-result-audit-record result)))
        (is (= 1 handler-calls))
        (is (eq :succeeded (effect-result-status result)))
        (is (effect-result-succeeded-p result))
        (is (eq effect (effect-result-effect result)))
        (is (equal (list :payload '(:value 42) :context-id (context-id context))
                   (effect-result-value result)))
        (is (string= "trace-effect" (getf record :trace-id)))
        (is (string= "corr-effect" (getf record :correlation-id)))
        (is (equal "trace-effect"
                   (context-trace-id (effect-result-context result))))
        (is (string= "effect" (subseq (effect-id effect) 0 6)))
        (is (equal '(:actor :test) (effect-metadata effect)))
        (is (= 1 (length (effect-pipeline-audit-records pipeline))))
        (is (= 1 (length audit-sink-records)))
        (is (eq :succeeded (getf (first audit-sink-records) :status)))))))

(test r1-effect-submit-disposes-pipeline-owned-fallback-context
  (with-platform ((make-fake-platform))
    (let* ((pipeline (make-effect-pipeline))
           (seen-context nil)
           (handler (make-effect-handler
                     :r1/fallback-context
                     (lambda (effect context)
                       (declare (ignore effect))
                       (setf seen-context context)
                       :ok))))
      (effect-pipeline-register-handler pipeline handler)
      (let ((result (submit-effect
                     pipeline (make-effect :r1/fallback-context))))
        (is (eq :succeeded (effect-result-status result)))
        (is (typep seen-context 'context))
        (is (eq seen-context (effect-result-context result)))
        (is (context-disposed-p seen-context))))))

(test r1-effect-pipeline-outcomes-policy-auth-missing-handler-and-failures
  (with-platform ((make-fake-platform))
    (let* ((context (make-context :trace-id "trace-outcomes"))
           (pipeline (make-effect-pipeline))
           (unknown (make-effect :r1/missing :context context)))
      (let ((result (submit-effect pipeline unknown)))
        (is (eq :no-handler (effect-result-status result)))
        (is (typep (effect-result-condition result) 'unknown-effect-handler))
        (is (string= "no-handler" (getf (effect-result-audit-record result) :reason))))
      (let* ((denied-pipeline
               (make-effect-pipeline
                :policy-checker (lambda (effect context)
                                  (declare (ignore effect context))
                                  (values nil "blocked by policy"))))
             (effect (make-effect :r1/test :context context))
             (result (submit-effect denied-pipeline effect)))
        (is (eq :denied (effect-result-status result)))
        (is (typep (effect-result-condition result) 'effect-denied))
        (is (string= "blocked by policy"
                     (effect-denied-reason (effect-result-condition result)))))
      (let* ((unauthorized-pipeline
               (make-effect-pipeline
                :authorization-checker (lambda (effect context)
                                         (declare (ignore effect context))
                                         (values nil "not allowed"))))
             (result (submit-effect unauthorized-pipeline
                                    (make-effect :r1/test :context context))))
        (is (eq :unauthorized (effect-result-status result)))
        (is (typep (effect-result-condition result) 'effect-unauthorized)))
      (effect-pipeline-register-handler
       pipeline
       (make-effect-handler :r1/error
                            (lambda (effect context)
                              (declare (ignore effect context))
                              (error "handler failure"))))
      (let ((result (submit-effect pipeline (make-effect :r1/error :context context))))
        (is (eq :failed (effect-result-status result)))
        (is (typep (effect-result-condition result) 'simple-error))))))

(test r1-kernel-governance-hook-governs-effect-pipeline
  (let* ((denied-operation :effect/execute)
         (requests '())
         (kernel (make-kernel
                  :authorize (lambda (request)
                               (push request requests)
                               (if (eq (getf request :operation) denied-operation)
                                   (values nil "effect denied by governance")
                                   t))))
         (pipeline (kernel-effect-pipeline kernel))
         (context (kernel-context kernel))
         (handler-calls 0))
    (effect-pipeline-register-handler
     pipeline
     (make-effect-handler
      :kernel/governed
      (lambda (effect handler-context)
        (declare (ignore effect handler-context))
        (incf handler-calls))))
    (let ((result (submit-effect pipeline
                                 (make-effect :kernel/governed :context context))))
      (is (eq :unauthorized (effect-result-status result)))
      (is (typep (effect-result-condition result) 'effect-unauthorized))
      (is (string= "effect denied by governance"
                   (effect-unauthorized-reason (effect-result-condition result))))
      (is (= 0 handler-calls))
      (let ((request (find :effect/execute requests
                           :key (lambda (entry) (getf entry :operation)))))
        (is (not (null request)))
        (is (eq :kernel/governed (getf request :effect-type)))
        (is (eq context (getf request :context)))))
    (setf denied-operation nil)
    (let ((result (submit-effect pipeline
                                 (make-effect :kernel/governed :context context))))
      (is (eq :succeeded (effect-result-status result)))
      (is (= 1 handler-calls)))))
(test r1-effect-pipeline-cancellation-deadline-and-reserved-contracts
  (with-platform ((make-fake-platform))
    (let* ((context (make-context))
           (called-p nil)
           (pipeline (make-effect-pipeline)))
      (effect-pipeline-register-handler
       pipeline
       (make-effect-handler :r1/cancel
                            (lambda (effect context)
                              (declare (ignore effect context))
                              (setf called-p t))))
      (let* ((token (make-cancellation-token))
             (effect (make-effect :r1/cancel
                                  :context context
                                  :cancellation-token token)))
        (cancel-cancellation-token token "stop effect")
        (let ((result (submit-effect pipeline effect)))
          (is (eq :cancelled (effect-result-status result)))
          (is (typep (effect-result-condition result) 'effect-cancelled))
          (is (not called-p))))
      (let ((result (submit-effect pipeline
                                   (make-effect :r1/cancel
                                                :context context
                                                :deadline 0))))
        (is (eq :timed-out (effect-result-status result)))
        (is (typep (effect-result-condition result) 'effect-timeout))
        (is (not called-p)))
      (let ((service-effect (make-service-call-effect :demo/service
                                                      :operation :call
                                                      :payload '(:arg 1)
                                                      :context context))
            (event-effect (make-event-publish-effect :demo/event
                                                     :payload '(:value 2)
                                                     :context context))
            (tool-effect (make-tool-execution-effect :demo/tool
                                                     :arguments '(:x 1)
                                                     :context context)))
        (is (eq +effect-type-service-call+ (effect-type service-effect)))
        (is (eq +effect-type-event-publish+ (effect-type event-effect)))
        (is (eq +effect-type-tool-execute+ (effect-type tool-effect)))
        (is (equal :demo/service
                   (getf (effect-payload service-effect) :service-id)))
        (is (equal :demo/event
                   (getf (effect-payload event-effect) :event-type)))
        (is (equal :demo/tool
                   (getf (effect-payload tool-effect) :tool-id)))))))

(test r1-effect-handler-contract-conflict-scope-ownership-and-unregister
  (with-platform ((make-fake-platform))
    (let* ((pipeline (make-effect-pipeline))
           (scope (make-scope :name :effect-handler-scope))
           (handler
             (make-effect-handler
              :r2/meta
              (lambda (effect context)
                (declare (ignore effect context))
                :ok)
              :id :handler/meta
              :owner :plugin/meta
              :description "metadata handler"
              :capabilities '(:tool/call :audit)
              :execution-requirements '(:timeout 5 :cancellable t)
              :result-semantics :last-value
              :error-semantics :propagate
              :resource-ownership '(:scope :owner))))
      (is (eq :handler/meta (effect-handler-id handler)))
      (is (eq :plugin/meta (effect-handler-owner handler)))
      (is (equal '(:tool/call :audit) (effect-handler-capabilities handler)))
      (is (equal '(:timeout 5 :cancellable t)
                 (effect-handler-execution-requirements handler)))
      (is (eq :last-value (effect-handler-result-semantics handler)))
      (is (eq :propagate (effect-handler-error-semantics handler)))
      (is (equal '(:scope :owner)
                 (effect-handler-resource-ownership handler)))
      (is (eq handler
              (effect-pipeline-register-handler
               pipeline handler :scope scope)))
      (is (eq handler (effect-pipeline-handler pipeline :r2/meta)))
      (signals effect-handler-conflict
        (effect-pipeline-register-handler
         pipeline
         (make-effect-handler :r2/meta
                              (lambda (effect context)
                                (declare (ignore effect context))
                                :replacement))))
      (let ((replacement
              (make-effect-handler
               :r2/meta
               (lambda (effect context)
                 (declare (ignore effect context))
                 :replacement))))
        (is (eq replacement
                (effect-pipeline-register-handler
                 pipeline replacement :scope scope :replace t)))
        (is (eq replacement (effect-pipeline-handler pipeline :r2/meta))))
      (is (effect-pipeline-unregister-handler pipeline :r2/meta))
      (is (null (effect-pipeline-handler pipeline :r2/meta)))
      (is (not (effect-pipeline-unregister-handler pipeline :r2/meta)))
      (let ((scoped
              (make-effect-handler
               :r2/scoped
               (lambda (effect context)
                 (declare (ignore effect context))
                 :scoped))))
        (effect-pipeline-register-handler pipeline scoped :scope scope)
        (is (eq scoped (effect-pipeline-handler pipeline :r2/scoped)))
        (scope-dispose scope)
        (is (null (effect-pipeline-handler pipeline :r2/scoped))))
      (signals invalid-effect
        (make-effect-handler :r2/invalid (lambda (effect context)
                                           (declare (ignore effect context))
                                           :ok)
                             :owner 42))
      (signals invalid-effect
        (make-effect-handler :r2/invalid (lambda (effect context)
                                           (declare (ignore effect context))
                                           :ok)
                             :capabilities '(:ok 42))))))

(test r1-effect-submit-inherits-context-active-scope-and-handler-audit
  (with-platform ((make-fake-platform))
    (let* ((pipeline (make-effect-pipeline))
           (scope (make-scope :name :effect-submit-scope))
           (context (make-context :trace-id "effect-inherit"
                                  :correlation-id "effect-corr"
                                  :active-scope scope))
           (captured-context nil)
           (captured-scope nil))
      (let ((handler
              (make-effect-handler
               :r2/inherit
               (lambda (effect context)
                 (declare (ignore effect))
                 (setf captured-context context
                       captured-scope (context-active-scope context))
                 :ok)
               :id :handler/inherit
               :owner :owner/inherit)))
        (effect-pipeline-register-handler pipeline handler))
      (let* ((result (submit-effect
                      pipeline
                      (make-effect :r2/inherit :context context)))
             (record (effect-result-audit-record result)))
        (is (eq :succeeded (effect-result-status result)))
        (is (eq context captured-context))
        (is (eq scope captured-scope))
        (is (string= "effect-inherit" (getf record :trace-id)))
        (is (string= "effect-corr" (getf record :correlation-id)))
        (is (string= (scope-id scope) (getf record :scope-id)))
        (is (eq :handler/inherit (getf record :handler-id)))
        (is (eq :owner/inherit (getf record :handler-owner))))
      (scope-dispose scope)
      (let ((result (submit-effect pipeline
                                   (make-effect :r2/inherit :context context))))
        (is (eq :denied (effect-result-status result)))
        (is (string= "scope-disposed"
                     (effect-denied-reason
                      (effect-result-condition result))))))))

(test r1-effect-submit-inherits-current-fiber-context
  (with-platform ((make-fake-platform))
    (let* ((pipeline (make-effect-pipeline))
           (base-context (make-context :trace-id "fiber-effect-trace"))
           (captured-context nil)
           (fiber-result nil))
      (effect-pipeline-register-handler
       pipeline
       (make-effect-handler
        :r2/fiber
        (lambda (effect context)
          (declare (ignore effect))
          (setf captured-context context)
          :ok)))
      (let ((fiber
              (make-fiber
               :context base-context
               :function
               (lambda ()
                 (setf fiber-result
                       (submit-effect pipeline
                                      (make-effect :r2/fiber)))
                 :done))))
        (fiber-start fiber)
        (is (eq :done (fiber-join fiber)))
        (is (eq :succeeded (effect-result-status fiber-result)))
        (is (typep captured-context 'context))
        (is (not (eq base-context captured-context)))
        (is (eq base-context (context-parent captured-context)))
        (is (string= "fiber-effect-trace"
                     (context-trace-id captured-context)))))))

(test r1-scope-disposal-timeout-bounds-unresponsive-cleanup
  (with-platform ((default-native-platform))
    (let* ((scope (make-scope :name :r1-timeout-scope))
           (cleanup-started nil)
           (earlier-cleanup-ran nil))
      (scope-register-cleanup scope (lambda () (setf earlier-cleanup-ran t)))
      (scope-register-cleanup scope
                              (lambda ()
                                (setf cleanup-started t)
                                (sleep 0.5)))
      (let ((errors (scope-dispose scope :signal-errors nil :timeout 0.02)))
        (is-true cleanup-started)
        (is (not earlier-cleanup-ran))
        (is (not (null errors)))
        (is (every (lambda (entry)
                     (typep (getf entry :condition)
                            'scope-cleanup-timeout))
                   errors))
        (is (eq scope
                (scope-cleanup-timeout-scope
                 (getf (first errors) :condition)))))
      (is (scope-disposed-p scope)))))

(test r1-kernel-stop-drains-managed-fibers-within-timeout
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (make-kernel))
               (started nil)
               (fiber
                 (make-fiber
                  :name "kernel-drain-test"
                  :supervisor (kernel-fiber-supervisor kernel)
                  :context (kernel-context kernel)
                  :function
                  (lambda ()
                    (setf started t)
                    (loop while (not (fiber-cancelled-p (current-fiber)))
                          do (sleep 0.005))
                    :drained))))
          (fiber-start fiber)
          (loop repeat 100 until started do (sleep 0.005))
          (is-true started)
          (is (= 1 (length (fiber-supervisor-fibers
                            (kernel-fiber-supervisor kernel)))))
          (is (eq kernel (kernel-stop kernel :timeout 2)))
          (is (fiber-completed-p fiber))
          (is (fiber-cancelled-p fiber))
          (is (null (fiber-supervisor-fibers
                     (kernel-fiber-supervisor kernel)))))))))

;;; K3 — Effect lifecycle gates, active tracking, and drain

(test r3-effect-lifecycle-gate-active-tracking-and-drain
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (make-kernel))
               (manager (kernel-plugin-manager kernel))
               (plugin (make-recording-plugin :effect-owner))
               (scope nil)
               (context nil)
               (handler-started nil)
               (worker-result nil)
               (worker nil)
               (calls 0))
          (kernel-register-plugin kernel plugin)
          (kernel-start kernel)
          (setf scope (kernel-plugin-scope kernel :effect-owner)
                context (make-context
                         :plugin-id :effect-owner
                         :active-scope scope
                         :cancellation-token (scope-cancellation-token scope)))
          (effect-pipeline-register-handler
           (kernel-effect-pipeline kernel)
           (make-effect-handler
            :r3/lifecycle
            (lambda (effect context)
              (declare (ignore effect context))
              (incf calls)
              (setf handler-started t)
              (let ((token (current-effect-cancellation-token)))
                (loop while (not (cancellation-token-cancelled-p token))
                      do (sleep 0.005)))
              :stopped)
            :id :handler/lifecycle
            :owner :effect-owner)
           :scope scope :owner :effect-owner)
          (let ((effect (make-effect :r3/lifecycle :context context)))
            (setf worker
                  (spawn-thread
                   (lambda ()
                     (setf worker-result
                           (submit-effect (kernel-effect-pipeline kernel) effect)))))
            (loop repeat 200
                  until (and handler-started
                             (= 1 (effect-pipeline-active-effect-count
                                   (kernel-effect-pipeline kernel))))
                  do (sleep 0.005))
            (is-true handler-started)
            (let ((active (effect-pipeline-active-effects
                           (kernel-effect-pipeline kernel)
                           :plugin-id :effect-owner)))
              (is (= 1 (length active)))
              (is (eq :effect-owner (getf (first active) :plugin-id)))
              (is (string= (scope-id scope) (getf (first active) :scope-id)))
              (is (eq :running (getf (first active) :status))))
            (plugin-manager-deactivate manager :effect-owner)
            (is (eq :deactivating (plugin-state plugin)))
            (let ((denied (submit-effect
                           (kernel-effect-pipeline kernel)
                           (make-effect :r3/lifecycle :context context))))
              (is (eq :denied (effect-result-status denied)))
              (is (string= "plugin-not-active"
                           (effect-denied-reason (effect-result-condition denied))))
              (is (eq :effect-owner
                      (getf (effect-result-audit-record denied) :plugin-id))))
            (is (= 1 calls))
            (is (= 0 (effect-pipeline-active-effect-count
                      (kernel-effect-pipeline kernel))))
            (is (eq plugin
                    (plugin-manager-stop manager :effect-owner :timeout 2)))
            (is (eq :stopped (plugin-state plugin)))
            (join-thread worker)
            (is (eq :cancelled (effect-result-status worker-result)))
            (is (= 0 (effect-pipeline-active-effect-count
                      (kernel-effect-pipeline kernel))))
            (let ((records (effect-pipeline-audit-records
                            (kernel-effect-pipeline kernel))))
              (is (= 2 (length records)))
              (is (every (lambda (record)
                           (eq :effect-owner (getf record :plugin-id)))
                         records))
              (is (member :cancelled
                          (mapcar (lambda (record)
                                    (getf record :status))
                                  records))))))))))

(test r1-effect-pipeline-drain-timeout-and-kernel-stop-escalation
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((reports '())
               (kernel (make-kernel
                        :on-failure (lambda (report)
                                      (push report reports))))
               (pipeline (kernel-effect-pipeline kernel))
               (started nil)
               (release nil)
               (conditions '())
               (worker nil))
          (effect-pipeline-register-handler
           pipeline
           (make-effect-handler
            :r3/stubborn
            (lambda (effect context)
              (declare (ignore effect context))
              (setf started t)
              (loop until release do (sleep 0.005))
              :done)))
          (setf worker
                (spawn-thread
                 (lambda ()
                   (submit-effect
                    pipeline
                    (make-effect :r3/stubborn
                                 :context (kernel-context kernel))))))
          (loop repeat 200 until (and started
                                     (= 1 (effect-pipeline-active-effect-count
                                           pipeline)))
                do (sleep 0.005))
          (is-true started)
          (handler-case
              (progn
                (kernel-stop kernel :timeout 0.03)
                (fail "Expected KERNEL-STOP-ERROR."))
            (kernel-stop-error (condition)
              (setf conditions (kernel-stop-error-errors condition))))
          (is (some (lambda (condition)
                      (typep condition 'effect-drain-timeout))
                    conditions))
          (is (eq :stopped (kernel-state kernel)))
          (is (= 1 (length reports)))
          (let ((report (first reports)))
            (is (eq :kernel-stop (getf report :operation)))
            (is (string= "shutdown-errors" (getf report :reason)))
            (is (eq kernel
                    (kernel-failure-kernel (getf report :condition)))))
          (is (= 1 (length (kernel-failures kernel))))
          (setf release t)
          (join-thread worker)
          (loop repeat 200
                until (zerop (effect-pipeline-active-effect-count pipeline))
                do (sleep 0.005))
          (is (zerop (effect-pipeline-active-effect-count pipeline))))))))

;;; K7 — Effect side-effect classification, retry policy, composition, and audit bounds

(test r4-effect-side-effect-retry-policy-and-composition
  (let ((platform (default-native-platform)))
    (with-platform (platform)
      (let* ((pipeline (make-effect-pipeline))
             (external (make-effect :r4/retry))
             (pure (make-effect :r4/retry :side-effect :pure))
             (retry-handler
               (make-effect-handler
                :r4/retry
                (lambda (effect context)
                  (declare (ignore effect context))
                  :ok)
                :retry-policy '(:retryable-p t :max-attempts 3
                                :backoff-seconds 0.1)))
             (idempotent-handler
               (make-effect-handler
                :r4/retry
                (lambda (effect context)
                  (declare (ignore effect context))
                  :ok)
                :retry-policy '(:retryable-p t :idempotent-p t)))
             (non-retry-handler
               (make-effect-handler
                :r4/retry
                (lambda (effect context)
                  (declare (ignore effect context))
                  :ok))))
        (is (eq :external (effect-side-effect external)))
        (is (eq :pure (effect-side-effect pure)))
        (signals invalid-effect
          (make-effect :r4/retry :side-effect :unknown))
        (is (equal '(:retryable-p t :max-attempts 3 :backoff-seconds 0.1)
                   (effect-handler-retry-policy retry-handler)))
        (signals invalid-effect
          (make-effect-handler
           :r4/bad-retry
           (lambda (effect context)
             (declare (ignore effect context))
             :ok)
           :retry-policy '(:retryable-p :maybe)))
        (is (not (effect-retry-eligible-p external retry-handler)))
        (is (effect-retry-eligible-p pure retry-handler))
        (is (effect-retry-eligible-p external idempotent-handler))
        (is (not (effect-retry-eligible-p external non-retry-handler)))
        (let ((calls '()))
          (effect-pipeline-register-handler
           pipeline
           (make-effect-handler
            :r4/step
            (lambda (effect context)
              (declare (ignore context))
              (let ((payload (effect-payload effect)))
                (push payload calls)
                (if (eq payload :bad)
                    (error "bad step")
                    payload)))))
          (let ((results
                  (submit-effects-in-sequence
                   pipeline
                   (list (make-effect :r4/step :payload :one)
                         (make-effect :r4/step :payload :two)
                         (make-effect :r4/step :payload :three)))))
            (is (= 3 (length results)))
            (is (every #'effect-result-succeeded-p results))
            (is (equal '(:one :two :three) (reverse calls))))
          (setf calls nil)
          (let ((results
                  (submit-effects-in-sequence
                   pipeline
                   (list (make-effect :r4/step :payload :bad)
                         (make-effect :r4/step :payload :skipped)))))
            (is (= 1 (length results)))
            (is (eq :failed (effect-result-status (first results))))
            (is (equal '(:bad) (reverse calls)))))
        (when (platform-threading-supported-p platform)
          (effect-pipeline-register-handler
           pipeline
           (make-effect-handler
            :r4/parallel
            (lambda (effect context)
              (declare (ignore context))
              (effect-payload effect))))
          (let ((results
                  (submit-effects-in-parallel
                   pipeline
                   (list (make-effect :r4/parallel :payload :a)
                         (make-effect :r4/parallel :payload :b)
                         (make-effect :r4/parallel :payload :c)))))
            (is (= 3 (length results)))
            (is (equal '(:a :b :c)
                       (mapcar #'effect-result-value results)))))))))

(test r4-effect-audit-bounds-and-sink-errors
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (pipeline (make-effect-pipeline
                    :audit-limit 2
                    :audit-sink (lambda (record)
                                  (declare (ignore record))
                                  (error "sink boom")))))
    (setf (context-diagnostics-sink context) sink)
    (signals invalid-effect
      (make-effect-pipeline :audit-limit 0))
    (effect-pipeline-register-handler
     pipeline
     (make-effect-handler
      :r4/audit
      (lambda (effect context)
        (declare (ignore effect context))
        :ok)))
    (loop repeat 3
          do (let ((result (submit-effect
                            pipeline
                            (make-effect :r4/audit :context context))))
               (is (eq :succeeded (effect-result-status result)))))
    (is (= 2 (effect-pipeline-audit-limit pipeline)))
    (is (= 2 (length (effect-pipeline-audit-records pipeline))))
    (is (= 1 (effect-pipeline-audit-dropped-count pipeline)))
    (let ((errors (effect-pipeline-audit-sink-errors pipeline)))
      (is (= 3 (length errors)))
      (is (every (lambda (entry)
                   (typep (getf entry :condition) 'simple-error))
                 errors)))
    (is (some (lambda (entry)
                (and (eq :error (getf entry :level))
                     (search "AUDIT SINK FAILED"
                             (string-upcase (getf entry :message)))))
              (recording-diagnostics-entries sink)))
    (is (eq pipeline (effect-pipeline-clear-audit pipeline)))
    (is (null (effect-pipeline-audit-records pipeline)))
    (is (null (effect-pipeline-audit-sink-errors pipeline)))
    (is (zerop (effect-pipeline-audit-dropped-count pipeline)))))
