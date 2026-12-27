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
