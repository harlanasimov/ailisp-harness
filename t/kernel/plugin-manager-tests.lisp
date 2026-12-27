(in-package #:ailh-tests)

(in-suite :ailh-plugin-manager)

(defclass pm-test-plugin (plugin)
  ((log :initarg :log
        :initform nil
        :reader pm-test-plugin-log)
   (fail-on :initarg :fail-on
            :initform nil
            :accessor pm-test-plugin-fail-on)
   (fail-remaining :initarg :fail-remaining
                   :initform nil
                   :accessor pm-test-plugin-fail-remaining)
   (stop-sleep :initarg :stop-sleep
               :initform nil
               :accessor pm-test-plugin-stop-sleep)
   (cleanup-sleep :initarg :cleanup-sleep
                  :initform nil
                  :accessor pm-test-plugin-cleanup-sleep)
   (health :initarg :health
           :initform :healthy
           :accessor pm-test-plugin-health)))

(defun make-pm-test-plugin
    (id &key log fail-on fail-remaining stop-sleep cleanup-sleep (health :healthy)
                required-dependencies optional-dependencies)
  (make-instance 'pm-test-plugin
                 :id id
                 :version "1.0.0"
                 :required-dependencies required-dependencies
                 :optional-dependencies optional-dependencies
                 :log log
                 :fail-on fail-on
                 :fail-remaining fail-remaining
                 :stop-sleep stop-sleep
                 :cleanup-sleep cleanup-sleep
                 :health health))

(defun %pm-test-record (plugin stage)
  (when (pm-test-plugin-log plugin)
    (vector-push-extend (list (plugin-id plugin) stage)
                        (pm-test-plugin-log plugin))))

(defun %pm-test-maybe-fail (plugin stage)
  (when (eq (pm-test-plugin-fail-on plugin) stage)
    (let ((remaining (pm-test-plugin-fail-remaining plugin)))
      (when (or (null remaining)
                (and (plusp remaining)
                     (progn (decf (pm-test-plugin-fail-remaining plugin)) t)))
        (error "Synthetic ~A failure for ~S." stage (plugin-id plugin))))))

(defmethod plugin-resolve ((plugin pm-test-plugin) resolver)
  (declare (ignore resolver))
  (%pm-test-record plugin :resolve)
  (%pm-test-maybe-fail plugin :resolve)
  t)

(defmethod plugin-initialize ((plugin pm-test-plugin) context)
  (declare (ignore context))
  (%pm-test-record plugin :initialize)
  (%pm-test-maybe-fail plugin :initialize)
  plugin)

(defmethod plugin-activate ((plugin pm-test-plugin) context)
  (declare (ignore context))
  (%pm-test-record plugin :activate)
  (%pm-test-maybe-fail plugin :activate)
  (let ((delay (pm-test-plugin-cleanup-sleep plugin)))
    (when (and delay (plusp delay))
      (plugin-register-resource
       (lambda () (sleep delay))
       :description "slow test cleanup")))
  plugin)

(defmethod plugin-deactivate ((plugin pm-test-plugin) context)
  (declare (ignore context))
  (%pm-test-record plugin :deactivate)
  (%pm-test-maybe-fail plugin :deactivate)
  plugin)

(defmethod plugin-stop ((plugin pm-test-plugin) context)
  (declare (ignore context))
  (%pm-test-record plugin :stop)
  (let ((delay (pm-test-plugin-stop-sleep plugin)))
    (when (and delay (plusp delay))
      (sleep delay)))
  (%pm-test-maybe-fail plugin :stop)
  plugin)

(defmethod plugin-unload ((plugin pm-test-plugin) context)
  (declare (ignore context))
  (%pm-test-record plugin :unload)
  (%pm-test-maybe-fail plugin :unload)
  plugin)

(defmethod plugin-health ((plugin pm-test-plugin) context)
  (declare (ignore context))
  (pm-test-plugin-health plugin))

(defclass pm-deactivation-plugin (plugin)
  ((resource-cleaned :initform nil
                     :accessor pm-deactivation-resource-cleaned)
   (listener-calls :initform 0
                   :accessor pm-deactivation-listener-calls)
   (fail-deactivate-p :initarg :fail-deactivate-p
                      :initform nil
                      :accessor pm-deactivation-fail-p)))

(defmethod plugin-activate ((plugin pm-deactivation-plugin) context)
  (declare (ignore context))
  (plugin-register-resource
   (lambda ()
     (setf (pm-deactivation-resource-cleaned plugin) t))
   :description "deactivation probe resource")
  (plugin-provide-service :pm/deactivation-service
                          :value :ready
                          :contract-version "1.0")
  (plugin-listen-event
   :pm/deactivation-event
   (lambda (event-context)
     (declare (ignore event-context))
     (incf (pm-deactivation-listener-calls plugin))
     :handled))
  plugin)

(defmethod plugin-deactivate ((plugin pm-deactivation-plugin) context)
  (declare (ignore context))
  (when (pm-deactivation-fail-p plugin)
    (error "Synthetic deactivate failure for ~S." (plugin-id plugin)))
  plugin)

(test plugin-manager-lifecycle-operations-and-state-history
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (log (make-event-log))
         (plugin (make-pm-test-plugin :alpha :log log)))
    (is (eq plugin (ailh-kernel:plugin-manager-register manager plugin)))
    (is (eq :registered (plugin-state plugin)))
    (is (equal '(:discovered :registered)
               (ailh-kernel:plugin-state-history plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-find manager :alpha)))
    (let ((plan (ailh-kernel:plugin-manager-resolve manager :alpha)))
      (is (getf plan :ok))
      (is (eq :resolved (plugin-state plugin)))
      (is (eq :alpha (getf plan :plugin-id))))
    (is (eq plugin (ailh-kernel:plugin-manager-initialize manager :alpha)))
    (is (eq :initialized (plugin-state plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-activate manager :alpha)))
    (is (eq :activated (plugin-state plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-deactivate manager :alpha)))
    (is (eq :deactivating (plugin-state plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-stop manager :alpha)))
    (is (eq :stopped (plugin-state plugin)))
    (is (equal '(:discovered :registered :resolved :initialized :activated
                 :deactivating :stopped)
               (ailh-kernel:plugin-state-history plugin)))
    (is (equal '((:alpha :resolve) (:alpha :initialize) (:alpha :activate)
                 (:alpha :deactivate) (:alpha :stop))
               (coerce log 'list)))
    (is (member plugin
                (ailh-kernel:plugin-manager-list manager :state :stopped)))
    ;; Idempotent repeated stop does not repeat lifecycle hooks or events.
    (is (eq plugin (ailh-kernel:plugin-manager-stop manager :alpha)))
    (is (equal '(:discovered :registered :resolved :initialized :activated
                 :deactivating :stopped)
               (ailh-kernel:plugin-state-history plugin)))
    ;; Stopped plugins can be restarted through the unified manager.
    (is (eq plugin (ailh-kernel:plugin-manager-restart manager :alpha)))
    (is (eq :activated (plugin-state plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-unload manager :alpha)))
    (is (eq :unloaded (plugin-state plugin)))
    (is (null (kernel-find-plugin kernel :alpha)))
    (is (eq plugin (ailh-kernel:plugin-manager-find manager :alpha)))
    (is (eq :unloaded (plugin-state plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-unload manager :alpha)))
    (is (equal '(:discovered :registered :resolved :initialized :activated
                 :deactivating :stopped :resolved :initialized :activated
                 :deactivating :stopped :unloaded)
               (ailh-kernel:plugin-state-history plugin)))))

(test plugin-manager-deactivate-cleans-services-subscriptions-and-resources
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (registry (kernel-service-registry kernel))
         (plugin (make-instance 'pm-deactivation-plugin
                                :id :deact-probe
                                :version "1.0.0")))
    (ailh-kernel:plugin-manager-register manager plugin)
    (kernel-start kernel)
    (is (eq :activated (plugin-state plugin)))
    (is (eq :available
            (service-definition-state
             (service-registry-find registry :pm/deactivation-service))))
    (is (= 1 (length (kernel-event-listeners
                      kernel :type :pm/deactivation-event))))
    (kernel-dispatch-event kernel :pm/deactivation-event
                           :data '(:probe t))
    (is (= 1 (pm-deactivation-listener-calls plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-deactivate manager :deact-probe)))
    (is (eq :deactivating (plugin-state plugin)))
    (is (pm-deactivation-resource-cleaned plugin))
    (is (null (kernel-plugin-scope kernel :deact-probe)))
    (is (null (service-registry-find registry :pm/deactivation-service)))
    (is (null (kernel-event-listeners
               kernel :type :pm/deactivation-event)))
    (kernel-dispatch-event kernel :pm/deactivation-event
                           :data '(:probe t))
    (is (= 1 (pm-deactivation-listener-calls plugin)))
    (is (eq plugin (ailh-kernel:plugin-manager-stop manager :deact-probe)))
    (is (eq :stopped (plugin-state plugin)))
    (ignore-errors (kernel-stop kernel))))

(test plugin-manager-deactivate-hook-failure-preserves-resources
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (registry (kernel-service-registry kernel))
         (plugin (make-instance 'pm-deactivation-plugin
                                :id :deact-fail
                                :version "1.0.0")))
    (ailh-kernel:plugin-manager-register manager plugin)
    (kernel-start kernel)
    (setf (pm-deactivation-fail-p plugin) t)
    (signals error
      (ailh-kernel:plugin-manager-deactivate manager :deact-fail))
    (is (eq :activated (plugin-state plugin)))
    (is (eq :available
            (service-definition-state
             (service-registry-find registry :pm/deactivation-service))))
    (is (= 1 (length (kernel-event-listeners
                      kernel :type :pm/deactivation-event))))
    (is (not (pm-deactivation-resource-cleaned plugin)))
    (is (not (null (kernel-plugin-scope kernel :deact-fail))))
    (setf (pm-deactivation-fail-p plugin) nil)
    (is (eq plugin
            (ailh-kernel:plugin-manager-deactivate manager :deact-fail)))
    (is (eq :deactivating (plugin-state plugin)))
    (is (pm-deactivation-resource-cleaned plugin))
    (is (null (service-registry-find registry :pm/deactivation-service)))
    (ignore-errors (kernel-stop kernel))))

(test plugin-manager-rejects-skipped-transitions-and-removed-states
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (plugin (make-pm-test-plugin :alpha)))
    (ailh-kernel:plugin-manager-register manager plugin)
    (signals ailh-kernel:invalid-plugin-state-transition
      (ailh-kernel:plugin-manager-activate manager :alpha))
    (signals ailh-kernel:invalid-plugin-state-transition
      (ailh-kernel:plugin-manager-initialize manager :alpha))
    (signals ailh-kernel:invalid-plugin-state-transition
      (ailh-kernel:transition-plugin-state plugin :started))
    (signals ailh-kernel:invalid-plugin-state-transition
      (ailh-kernel:transition-plugin-state plugin :new))
    (is (eq :registered (plugin-state plugin)))
    (signals ailh-kernel:invalid-plugin-state-transition
      (ailh-kernel:plugin-manager-deactivate manager :alpha))
    (is (null (find-symbol "PLUGIN-STATUS" :ailh-kernel)))
    (is (null (find-symbol "PLUGIN-START" :ailh-kernel)))
    (is (null (find-symbol "PLUGIN-DISPOSE" :ailh-kernel)))
    (ignore-errors (kernel-stop kernel))))

(test plugin-manager-discovers-and-registers-external-manifest
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (directory (asdf:system-relative-pathname
                     "ailh-tests" "examples/plugins/"))
         (descriptors (ailh-kernel:plugin-manager-discover manager directory)))
    (is (equal '(:hello)
               (mapcar #'ailh-kernel:plugin-descriptor-id descriptors)))
    (is (null (kernel-plugins kernel)))
    (let ((plugin (ailh-kernel:plugin-manager-register
                   manager (first descriptors))))
      (is (eq :registered (plugin-state plugin)))
      (is (eq :hello (plugin-id plugin)))
      (is (eq plugin (ailh-kernel:plugin-manager-find manager :hello)))
      (is (getf (ailh-kernel:plugin-manager-resolve manager :hello) :ok))
      (is (eq :resolved (plugin-state plugin)))
      (is (eq plugin (ailh-kernel:plugin-manager-initialize manager :hello)))
      (is (eq plugin (ailh-kernel:plugin-manager-activate manager :hello)))
      (is (eq :activated (plugin-state plugin)))
      (is (eq plugin (ailh-kernel:plugin-manager-unload manager :hello)))
      (is (eq :unloaded (plugin-state plugin)))
      (is (null (kernel-find-plugin kernel :hello))))))

(test plugin-manager-failure-isolation-and-controlled-recovery
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (broken (make-pm-test-plugin :broken :fail-on :activate
                                      :fail-remaining 1))
         (healthy (make-pm-test-plugin :healthy)))
    (ailh-kernel:plugin-manager-register manager broken)
    (ailh-kernel:plugin-manager-register manager healthy)
    (ailh-kernel:plugin-manager-resolve manager :broken)
    (ailh-kernel:plugin-manager-initialize manager :broken)
    (signals error
      (ailh-kernel:plugin-manager-activate manager :broken))
    (is (eq :failed (plugin-state broken)))
    (is (eq :registered (plugin-state healthy)))
    (ailh-kernel:plugin-manager-resolve manager :healthy)
    (ailh-kernel:plugin-manager-initialize manager :healthy)
    (is (eq healthy (ailh-kernel:plugin-manager-activate manager :healthy)))
    (is (eq :activated (plugin-state healthy)))
    (let ((report (ailh-kernel:plugin-manager-health manager :broken)))
      (is (not (getf report :ok)))
      (is (eq :unhealthy (getf (first (getf report :plugins)) :health)))
      (is (member :broken (getf report :failed-plugins))))
    (is (eq broken (ailh-kernel:plugin-manager-recover manager :broken)))
    (is (eq :activated (plugin-state broken)))
    (is (member :resolved (ailh-kernel:plugin-state-history broken)))
    (ignore-errors (kernel-stop kernel))))

(test plugin-manager-dependency-order-cycle-and-shutdown-guards
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (log (make-event-log))
         (provider (make-pm-test-plugin :provider :log log))
         (consumer (make-pm-test-plugin :consumer
                                        :log log
                                        :required-dependencies '(:provider)))
         (unrelated (make-pm-test-plugin :unrelated :log log)))
    (ailh-kernel:plugin-manager-register manager provider)
    (ailh-kernel:plugin-manager-register manager consumer)
    (ailh-kernel:plugin-manager-register manager unrelated)
    (kernel-start kernel)
    (is (equal '(:provider :consumer :unrelated)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (signals ailh-kernel:plugin-has-dependents
      (ailh-kernel:plugin-manager-stop manager :provider))
    (is (eq :activated (plugin-state provider)))
    (signals ailh-kernel:plugin-has-dependents
      (ailh-kernel:plugin-manager-deactivate manager :provider))
    (is (eq :activated (plugin-state provider)))
    (setf (fill-pointer log) 0)
    (kernel-stop kernel)
    (is (equal '((:unrelated :deactivate) (:unrelated :stop)
                 (:consumer :deactivate) (:consumer :stop)
                 (:provider :deactivate) (:provider :stop))
               (coerce log 'list))))
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (alpha (make-pm-test-plugin :alpha
                                     :required-dependencies '(:beta)))
         (beta (make-pm-test-plugin :beta
                                    :required-dependencies '(:alpha))))
    (ailh-kernel:plugin-manager-register manager alpha)
    (ailh-kernel:plugin-manager-register manager beta)
    (signals ailh-kernel:plugin-dependency-cycle
      (kernel-start kernel))
    (is (eq :created (kernel-state kernel)))
    (is (eq :registered (plugin-state alpha)))
    (is (eq :registered (plugin-state beta)))))

(test plugin-manager-shutdown-timeout-rolls-back-and-bounds-stop
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (plugin (make-pm-test-plugin :slow :stop-sleep 0.3)))
    (ailh-kernel:plugin-manager-register manager plugin)
    (ailh-kernel:plugin-manager-resolve manager :slow)
    (ailh-kernel:plugin-manager-initialize manager :slow)
    (ailh-kernel:plugin-manager-activate manager :slow)
    (signals ailh-kernel:plugin-shutdown-timeout
      (ailh-kernel:plugin-manager-stop manager :slow :timeout 0.02))
    (is (eq :activated (plugin-state plugin)))
    (setf (pm-test-plugin-stop-sleep plugin) nil)
    (is (eq plugin (ailh-kernel:plugin-manager-stop manager :slow)))
    (is (eq :stopped (plugin-state plugin)))
    (ignore-errors (kernel-stop kernel))))

(test plugin-manager-stop-timeout-bounds-scope-cleanup
  (with-platform ((default-native-platform))
    (let* ((kernel (make-kernel))
           (manager (ailh-kernel:kernel-plugin-manager kernel))
           (plugin (make-pm-test-plugin :slow-cleanup :cleanup-sleep 0.5)))
      (ailh-kernel:plugin-manager-register manager plugin)
      (ailh-kernel:plugin-manager-resolve manager :slow-cleanup)
      (ailh-kernel:plugin-manager-initialize manager :slow-cleanup)
      (ailh-kernel:plugin-manager-activate manager :slow-cleanup)
      (signals ailh-kernel:plugin-shutdown-timeout
        (ailh-kernel:plugin-manager-stop manager :slow-cleanup :timeout 0.02))
      (is (eq :stopped (plugin-state plugin)))
      (is (null (kernel-plugin-scope kernel :slow-cleanup)))
      (ignore-errors (kernel-stop kernel)))))

(test plugin-manager-manifest-declares-lifecycle-services-events-and-policy
  (let ((descriptor
          (ailh-kernel:make-plugin-descriptor
           :id :provider/example
           :system "ailh-plugin-hello"
           :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
           :version "1.2.3"
           :kernel-compatibility '(:min-version "0.3.1" :max-version "9.0.0")
           :dependencies '(:required ((:id :core :min-version "0.2.0"))
                           :optional (:extra))
           :lifecycle '(:activate "AILH-KERNEL:PLUGIN-ACTIVATE")
           :provides '(:services ((:id :example/service :version "1.0"))
                       :events ((:type :example/event)))
           :consumes '(:services ((:id :prompt-registry
                                       :contract-version "1.0"
                                       :required t))
                       :events ((:type :kernel/service-available)))
           :configuration '(:required (:api-key))
           :capabilities '(:example-capability)
           :permissions '(:network.outbound)
           :metadata '(:owner "tests"))))
    (is (eq :provider/example (ailh-kernel:plugin-descriptor-id descriptor)))
    (is (equal '(:core)
               (ailh-kernel:plugin-descriptor-required-dependencies descriptor)))
    (is (equal '(:extra)
               (ailh-kernel:plugin-descriptor-optional-dependencies descriptor)))
    (is (equal '((:id :example/service :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services descriptor)))
    (is (equal '((:id :prompt-registry :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-services descriptor)))
    (is (equal '((:type :example/event))
               (ailh-kernel:plugin-descriptor-published-events descriptor)))
    (is (equal '((:type :kernel/service-available))
               (ailh-kernel:plugin-descriptor-subscribed-events descriptor)))
    (is (equal '(:required (:api-key))
               (ailh-kernel:plugin-descriptor-configuration-requirements descriptor)))
    (is (equal '(:example-capability)
               (ailh-kernel:plugin-descriptor-capabilities descriptor)))
    (is (equal '(:network.outbound)
               (ailh-kernel:plugin-descriptor-permissions descriptor)))
    (is (equal '(:owner "tests")
               (ailh-kernel:plugin-descriptor-metadata descriptor)))
    (is (search "PLUGIN-ACTIVATE"
                (getf (ailh-kernel:plugin-descriptor-lifecycle-entry-points
                       descriptor)
                      :activate)))
    (is (getf (ailh-kernel:plugin-descriptor-compatibility-report descriptor)
              :ok))))

;;; K5 — unified governance hooks on direct Kernel APIs

(test governance-hooks-cover-direct-plugin-scope-service-and-event-paths
  (let* ((denied-operation nil)
         (last-request nil)
         (kernel (make-kernel
                  :authorize
                  (lambda (request)
                    (setf last-request request)
                    (if (eq (getf request :operation) denied-operation)
                        (values nil (format nil "denied ~A" denied-operation))
                        t))))
         (manager (kernel-plugin-manager kernel))
         (plugin (make-instance 'pm-test-plugin
                                :id :gov-probe
                                :version "1.0.0"
                                :capabilities '(:probe/capability)
                                :permissions '(:probe/permission)))
         (root-scope (kernel-root-scope kernel))
         (registry (kernel-service-registry kernel)))
    (plugin-manager-register manager plugin)
    (plugin-manager-resolve manager :gov-probe)
    (plugin-manager-initialize manager :gov-probe)
    (setf denied-operation :plugin/activate)
    (signals kernel-governance-denied
      (plugin-manager-activate manager :gov-probe))
    (is (eq :initialized (plugin-state plugin)))
    (setf denied-operation nil)
    (plugin-manager-activate manager :gov-probe)
    (plugin-manager-stop manager :gov-probe)
    (is (eq :stopped (plugin-state plugin)))
    (setf denied-operation :plugin/recover)
    (let ((condition nil))
      (handler-case
          (plugin-manager-recover manager :gov-probe)
        (kernel-governance-denied (caught) (setf condition caught)))
      (is (not (null condition)))
      (is (eq :stopped (plugin-state plugin)))
      (is (equal '(:probe/capability)
                 (getf (kernel-governance-denied-request condition)
                       :capabilities)))
      (is (equal '(:probe/permission)
                 (getf (kernel-governance-denied-request condition)
                       :permissions))))
    (setf denied-operation :scope/resource-add)
    (let ((before (length (scope-owned-resources root-scope))))
      (signals kernel-governance-denied
        (scope-register-cleanup root-scope (lambda () nil)))
      (is (= before (length (scope-owned-resources root-scope)))))
    (setf denied-operation :scope/register)
    (signals kernel-governance-denied
      (scope-register root-scope :gov :entry :value))
    (setf denied-operation nil)
    (service-registry-register registry :gov/service :value :ready)
    (setf denied-operation :deactivate)
    (signals kernel-governance-denied
      (service-registry-deactivate registry :gov/service))
    (is (eq :available (service-registry-state registry :gov/service)))
    (setf denied-operation :fail)
    (signals kernel-governance-denied
      (service-registry-fail registry :gov/service))
    (is (eq :available (service-registry-state registry :gov/service)))
    (setf denied-operation :unregister)
    (signals kernel-governance-denied
      (service-registry-unregister registry :gov/service))
    (is (not (null (service-registry-find registry :gov/service))))
    (setf denied-operation :publish)
    (signals kernel-governance-denied
      (dispatch-event (kernel-event-bus kernel)
                      (make-runtime-event :gov/probe :kernel kernel)))
    (setf denied-operation nil)
    (is (eq :publish (getf last-request :operation)))
    (ignore-errors (kernel-stop kernel))))

;;; K6 — lifecycle serialization and fatal failure escalation

(test plugin-manager-serializes-concurrent-stop-operations
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (make-kernel))
               (manager (kernel-plugin-manager kernel))
               (log (make-event-log))
               (plugin (make-pm-test-plugin :serial :log log :stop-sleep 0.05))
               (first-result nil)
               (second-result nil))
          (plugin-manager-register manager plugin)
          (plugin-manager-resolve manager :serial)
          (plugin-manager-initialize manager :serial)
          (plugin-manager-activate manager :serial)
          (setf (fill-pointer log) 0)
          (let ((first-worker
                  (spawn-thread
                   (lambda ()
                     (setf first-result
                           (plugin-manager-stop manager :serial)))))
                (second-worker
                  (spawn-thread
                   (lambda ()
                     (setf second-result
                           (plugin-manager-stop manager :serial))))))
            (join-thread first-worker)
            (join-thread second-worker))
          (is (eq plugin first-result))
          (is (eq plugin second-result))
          (is (eq :stopped (plugin-state plugin)))
          (is (equal '((:serial :deactivate) (:serial :stop))
                     (coerce log 'list)))
          (ignore-errors (kernel-stop kernel)))))))

(test kernel-fatal-failure-report-and-host-callback
  (let* ((reports '())
         (kernel (make-kernel
                  :on-failure (lambda (report)
                                (push report reports))))
         (failure (kernel-report-failure
                   kernel :probe-consistency
                   (make-condition 'simple-error
                                   :format-control "broken invariant")
                   :reason "invariant-failed")))
    (is (typep failure 'kernel-failure))
    (is (eq kernel (kernel-failure-kernel failure)))
    (is (eq :probe-consistency (kernel-failure-operation failure)))
    (is (string= "invariant-failed" (kernel-failure-reason failure)))
    (is (typep (kernel-failure-cause failure) 'simple-error))
    (is (= 1 (length reports)))
    (let ((report (first reports)))
      (is (eq failure (getf report :condition)))
      (is (eq :probe-consistency (getf report :operation)))
      (is (string= "invariant-failed" (getf report :reason)))
      (is (eq kernel (getf report :kernel))))
    (is (equal (list failure) (kernel-failures kernel)))
    (is (eq kernel (kernel-clear-failures kernel)))
    (is (null (kernel-failures kernel)))))

(defparameter *pm-test-declared-health* :healthy)

(defun pm-test-declared-health-entry-point (plugin context)
  (declare (ignore plugin context))
  *pm-test-declared-health*)

(defvar *pm-test-migrate-calls* nil)

(defun pm-test-declared-migrate-entry-point (plugin from-version context)
  (declare (ignore plugin context))
  (push from-version *pm-test-migrate-calls*)
  t)

(test plugin-manager-honors-manifest-health-and-migrate-entry-points
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (plugin (make-instance 'pm-test-plugin
                                :id :health-hook
                                :version "1.0.0"
                                :lifecycle-entry-points
                                '(:health pm-test-declared-health-entry-point))))
    (ailh-kernel:plugin-manager-register manager plugin)
    (ailh-kernel:plugin-manager-resolve manager :health-hook)
    (ailh-kernel:plugin-manager-initialize manager :health-hook)
    (ailh-kernel:plugin-manager-activate manager :health-hook)
    (let ((*pm-test-declared-health* :degraded))
      (let ((report (ailh-kernel:plugin-manager-health manager :health-hook)))
        (is (eq :degraded (getf (first (getf report :plugins)) :health)))
        (is (not (getf report :ok)))))
    (is (not (null (find :health-changed (recording-observer-events observer)
                         :key #'lifecycle-event-type))))
    (let* ((*pm-test-declared-health* :healthy)
           (report (ailh-kernel:plugin-manager-health manager :health-hook))
           (changes (remove-if-not
                     (lambda (event)
                       (eq :health-changed (lifecycle-event-type event)))
                     (recording-observer-events observer))))
      (is (eq :healthy (getf (first (getf report :plugins)) :health)))
      (is (= 2 (length changes)))
      (is (eq :degraded (getf (lifecycle-event-data (second changes))
                              :from-health)))
      (is (eq :healthy (getf (lifecycle-event-data (second changes))
                             :to-health)))))
  (let* ((kernel (make-kernel))
         (old (make-instance 'pm-test-plugin
                             :id :migrate-hook
                             :version "1.0.0"))
         (new (make-instance 'pm-test-plugin
                             :id :migrate-hook
                             :version "2.0.0"
                             :lifecycle-entry-points
                             '(:migrate pm-test-declared-migrate-entry-point)))
         (*pm-test-migrate-calls* nil))
    (kernel-register-plugin kernel old)
    (is (eq new (kernel-upgrade-plugin kernel :migrate-hook new)))
    (is (equal '("1.0.0") *pm-test-migrate-calls*))
    (ignore-errors (kernel-stop kernel))))

(test plugin-manager-replaces-plugin-instances-and-descriptors
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (old (make-pm-test-plugin :replaceable))
         (new (make-pm-test-plugin :replaceable)))
    (ailh-kernel:plugin-manager-register manager old)
    (kernel-start kernel)
    (is (eq :activated (plugin-state old)))
    (is (eq new (ailh-kernel:plugin-manager-replace
                 manager :replaceable new)))
    (is (eq :unloaded (plugin-state old)))
    (is (eq :activated (plugin-state new)))
    (is (eq new (kernel-find-plugin kernel :replaceable)))
    (is (eq new (ailh-kernel:plugin-manager-find manager :replaceable)))
    (ignore-errors (kernel-stop kernel)))
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (old (make-pm-test-plugin :replaceable-desc))
         (descriptor
           (ailh-kernel:make-plugin-descriptor
            :id :replaceable-desc
            :system "ailh-plugin-hello"
            :factory (lambda (&rest initargs)
                       (apply #'make-instance 'pm-test-plugin
                              :id :replaceable-desc
                              :version "1.0.0"
                              initargs)))))
    (ailh-kernel:plugin-manager-register manager old)
    (kernel-start kernel)
    (let ((replacement
            (ailh-kernel:plugin-manager-replace
             manager :replaceable-desc descriptor)))
      (is (eq :unloaded (plugin-state old)))
      (is (eq :activated (plugin-state replacement)))
      (is (eq replacement (kernel-find-plugin kernel :replaceable-desc)))
      (is (eq descriptor
              (gethash :replaceable-desc
                       (ailh-kernel::%plugin-manager-definitions manager)))))
    (ignore-errors (kernel-stop kernel))))
