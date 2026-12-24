(in-package #:ailh-tests)

(in-suite :ailh-lifecycle-faults)

(defclass lifecycle-fault-resource ()
  ((platform :initarg :platform :reader lifecycle-fault-resource-platform)
   (plugin-scope :initarg :plugin-scope :reader lifecycle-fault-resource-plugin-scope)
   (child-scope :initarg :child-scope :reader lifecycle-fault-resource-child-scope)
   (thread :initarg :thread :initform nil :reader lifecycle-fault-resource-thread)
   (stop-flag :initarg :stop-flag :initform nil :reader lifecycle-fault-resource-stop-flag)
   (process :initarg :process :initform nil :reader lifecycle-fault-resource-process)
   (cleanup-count :initform 0 :accessor lifecycle-fault-resource-cleanup-count)
   (cleaned-p :initform nil :accessor lifecycle-fault-resource-cleaned-p)
   (process-dead-p :initform nil :accessor lifecycle-fault-resource-process-dead-p)
   (process-closed-p :initform nil :accessor lifecycle-fault-resource-process-closed-p)))

(defclass lifecycle-fault-plugin (plugin)
  ((resources :initform nil
              :accessor lifecycle-fault-plugin-resources)
   (fail-on :initarg :fail-on
            :initform nil
            :reader lifecycle-fault-plugin-fail-on)
   (fail-attempts :initarg :fail-attempts
                  :initform t
                  :reader lifecycle-fault-plugin-fail-attempts)
   (provided-services :initarg :provided-services
                      :initform nil
                      :reader lifecycle-fault-plugin-provided-services)
   (context-key :initarg :context-key
                :initform nil
                :reader lifecycle-fault-plugin-context-key)
   (context-cleanup-effect-p :initarg :context-cleanup-effect-p
                             :initform t
                             :reader lifecycle-fault-plugin-context-cleanup-effect-p)
   (resource-phase :initarg :resource-phase
                   :initform :start
                   :reader lifecycle-fault-plugin-resource-phase)
   (initialize-attempts :initform 0
                        :accessor lifecycle-fault-plugin-initialize-attempts)
   (start-attempts :initform 0
                   :accessor lifecycle-fault-plugin-start-attempts)
   (stop-attempts :initform 0
                  :accessor lifecycle-fault-plugin-stop-attempts)))

(defun make-lifecycle-fault-plugin
    (id &key depends-on (version "0.2.0")
                required-service-injections optional-service-injections
                provided-services service-contracts fail-on
                (fail-attempts t)
                context-key (context-cleanup-effect-p t)
                (resource-phase :start))
  (make-instance 'lifecycle-fault-plugin
                 :id id
                 :version version
                 :depends-on depends-on
                 :required-service-injections required-service-injections
                 :optional-service-injections optional-service-injections
                 :service-contracts
                 (or service-contracts
                     (loop for service in provided-services
                           collect (list :id (getf service :id)
                                         :version (getf service :contract-version
                                                        "1.0"))))
                 :provided-services provided-services
                 :fail-on fail-on
                 :fail-attempts fail-attempts
                 :context-key context-key
                 :context-cleanup-effect-p context-cleanup-effect-p
                 :resource-phase resource-phase))

(defun lifecycle-fault-plugin-latest-resource (plugin)
  (first (lifecycle-fault-plugin-resources plugin)))

(defun lifecycle-fault-plugin-active-resources (plugin)
  (remove-if #'lifecycle-fault-resource-cleaned-p
             (lifecycle-fault-plugin-resources plugin)))

(defun %lifecycle-fault-attempt-fails-p (plugin phase attempt)
  (and (eq (lifecycle-fault-plugin-fail-on plugin) phase)
       (let ((attempts (lifecycle-fault-plugin-fail-attempts plugin)))
         (or (eq attempts t)
             (member attempt attempts)))))

(defun %lifecycle-fault-safe-thread-alive-p (thread platform)
  (and thread
       (handler-case (ailh-platform:thread-alive-p thread platform)
         (error () nil))))

(defun %lifecycle-fault-safe-process-alive-p (process)
  (and process
       (handler-case (ailh-platform:host-process-alive-p process)
         (error () nil))))

(defun %lifecycle-fault-resource-cleanup (resource)
  (unless (lifecycle-fault-resource-cleaned-p resource)
    (let ((platform (lifecycle-fault-resource-platform resource))
          (thread (lifecycle-fault-resource-thread resource))
          (stop-flag (lifecycle-fault-resource-stop-flag resource))
          (process (lifecycle-fault-resource-process resource)))
      (when (and thread stop-flag)
        (setf (atomic-value stop-flag) t)
        (handler-case
            (join-thread thread :timeout 2 :platform platform)
          (error () nil)))
      (when process
        (handler-case
            (progn
              (when (%lifecycle-fault-safe-process-alive-p process)
                (ailh-platform:host-process-kill process :term)
                (ailh-platform:host-process-wait process 2)
                (when (%lifecycle-fault-safe-process-alive-p process)
                  (ailh-platform:host-process-kill process :kill)
                  (ailh-platform:host-process-wait process 1)))
              (setf (lifecycle-fault-resource-process-dead-p resource)
                    (not (%lifecycle-fault-safe-process-alive-p process))))
          (error ()
            (setf (lifecycle-fault-resource-process-dead-p resource) nil)))
        (handler-case
            (progn
              (ailh-platform:host-process-close process)
              (setf (lifecycle-fault-resource-process-closed-p resource) t))
          (error () nil))))
    (incf (lifecycle-fault-resource-cleanup-count resource))
    (setf (lifecycle-fault-resource-cleaned-p resource) t))
  resource)

(defun %lifecycle-fault-start-resource (plugin label)
  (let* ((platform (default-native-platform))
         (plugin-scope (current-plugin-scope))
         (child-scope (make-scope :parent plugin-scope
                                  :name label))
         (stop-flag
           (when (platform-threading-supported-p platform)
             (make-atomic :initial-value nil :platform platform)))
         (thread
           (when stop-flag
             (spawn-thread
              (lambda ()
                (loop while (not (atomic-value stop-flag))
                      do (sleep 0.01)))
              :name (format nil "lifecycle-fault-~A" label)
              :platform platform)))
         (process
           (when (and (host-program-supported-p)
                      (probe-file "/bin/sleep"))
             (run-host-program "/bin/sleep" '("30")
                               :wait nil :search nil
                               :input :stream :output :stream :error :output)))
         (resource
           (make-instance 'lifecycle-fault-resource
                          :platform platform
                          :plugin-scope plugin-scope
                          :child-scope child-scope
                          :thread thread
                          :stop-flag stop-flag
                          :process process)))
    (push resource (lifecycle-fault-plugin-resources plugin))
    (plugin-register-effect
     (lambda () (%lifecycle-fault-resource-cleanup resource))
     :description (format nil "lifecycle fault resource ~A" label))
    resource))

(defun %lifecycle-fault-set-context (plugin context)
  (let ((key (lifecycle-fault-plugin-context-key plugin)))
    (when key
      (context-set context key :started)
      (when (lifecycle-fault-plugin-context-cleanup-effect-p plugin)
        (plugin-register-effect
         (lambda ()
           (when (eq (context-get context key nil) :started)
             (context-remove context key)))
         :description "remove lifecycle fault context key")))))

(defmethod plugin-initialize ((plugin lifecycle-fault-plugin) context)
  (declare (ignore context))
  (let ((attempt (incf (lifecycle-fault-plugin-initialize-attempts plugin))))
    (when (eq (lifecycle-fault-plugin-resource-phase plugin) :initialize)
      (%lifecycle-fault-start-resource
       plugin (format nil "~A-initialize-~D" (plugin-id plugin) attempt)))
    (when (%lifecycle-fault-attempt-fails-p plugin :initialize attempt)
      (error "Synthetic initialize failure for ~S (attempt ~D)."
             (plugin-id plugin) attempt)))
  plugin)

(defmethod plugin-start ((plugin lifecycle-fault-plugin) context)
  (let ((attempt (incf (lifecycle-fault-plugin-start-attempts plugin))))
    (%lifecycle-fault-set-context plugin context)
    (when (eq (lifecycle-fault-plugin-resource-phase plugin) :start)
      (%lifecycle-fault-start-resource
       plugin (format nil "~A-start-~D" (plugin-id plugin) attempt)))
    (dolist (service (lifecycle-fault-plugin-provided-services plugin))
      (plugin-provide-service (getf service :id)
                              :value (getf service :value)
                              :contract-version
                              (getf service :contract-version "1.0")))
    (when (%lifecycle-fault-attempt-fails-p plugin :start attempt)
      (error "Synthetic start failure for ~S (attempt ~D)."
             (plugin-id plugin) attempt)))
  plugin)

(defmethod plugin-stop ((plugin lifecycle-fault-plugin) context)
  (declare (ignore context))
  (let ((attempt (incf (lifecycle-fault-plugin-stop-attempts plugin))))
    (when (%lifecycle-fault-attempt-fails-p plugin :stop attempt)
      (error "Synthetic stop failure for ~S (attempt ~D)."
             (plugin-id plugin) attempt)))
  plugin)

(defun %lifecycle-fault-assert-resource-active (resource label)
  (is (not (lifecycle-fault-resource-cleaned-p resource))
      "~A resource should still be active" label)
  (is (zerop (lifecycle-fault-resource-cleanup-count resource))
      "~A resource should not have been disposed" label)
  (is (not (scope-disposed-p
            (lifecycle-fault-resource-plugin-scope resource)))
      "~A plugin scope should still be active" label)
  (is (not (scope-disposed-p
            (lifecycle-fault-resource-child-scope resource)))
      "~A child scope should still be active" label)
  (let ((thread (lifecycle-fault-resource-thread resource))
        (platform (lifecycle-fault-resource-platform resource))
        (process (lifecycle-fault-resource-process resource)))
    (when thread
      (is (%lifecycle-fault-safe-thread-alive-p thread platform)
          "~A worker thread should be alive" label))
    (when process
      (is (%lifecycle-fault-safe-process-alive-p process)
          "~A process should be alive" label))))

(defun %lifecycle-fault-assert-resource-cleaned (resource label)
  (is (lifecycle-fault-resource-cleaned-p resource)
      "~A resource should be cleaned" label)
  (is (= 1 (lifecycle-fault-resource-cleanup-count resource))
      "~A resource cleanup should run exactly once" label)
  (is (scope-disposed-p
       (lifecycle-fault-resource-plugin-scope resource))
      "~A plugin scope should be disposed" label)
  (is (scope-disposed-p
       (lifecycle-fault-resource-child-scope resource))
      "~A child scope should be disposed" label)
  (let ((thread (lifecycle-fault-resource-thread resource))
        (platform (lifecycle-fault-resource-platform resource))
        (process (lifecycle-fault-resource-process resource)))
    (when thread
      (is (not (%lifecycle-fault-safe-thread-alive-p thread platform))
          "~A worker thread should have terminated" label))
    (when process
      (is (lifecycle-fault-resource-process-dead-p resource)
          "~A process should have terminated" label)
      (is (lifecycle-fault-resource-process-closed-p resource)
          "~A process handle should be closed" label)
      (is (not (%lifecycle-fault-safe-process-alive-p process))
          "~A process should not be alive after close" label))))

(defun %lifecycle-fault-assert-plugin-resources-cleaned (plugin label)
  (let ((resources (reverse (lifecycle-fault-plugin-resources plugin))))
    (is (not (null resources))
        "~A should have created fault-injection resources" label)
    (loop for resource in resources
          for index from 1
          do (%lifecycle-fault-assert-resource-cleaned
              resource (format nil "~A resource ~D" label index)))))

(defun %lifecycle-fault-cleanup-artifacts (plugins)
  (dolist (plugin plugins)
    (when plugin
      (dolist (resource (lifecycle-fault-plugin-resources plugin))
        (unless (lifecycle-fault-resource-cleaned-p resource)
          (%lifecycle-fault-resource-cleanup resource))
        (let ((child (lifecycle-fault-resource-child-scope resource))
              (scope (lifecycle-fault-resource-plugin-scope resource)))
          (unless (scope-disposed-p child)
            (scope-dispose child :signal-errors nil))
          (unless (scope-disposed-p scope)
            (scope-dispose scope :signal-errors nil))))))
  nil)

(defun %lifecycle-fault-health-entry (health plugin-id)
  (find plugin-id (getf health :plugins)
        :key (lambda (entry) (getf entry :id))
        :test #'eq))

(defun %lifecycle-fault-doctor-issue (doctor plugin-id)
  (find-if (lambda (issue)
             (and (eq plugin-id (getf issue :plugin-id))
                  (eq :plugin-failed (getf issue :issue))))
           (getf doctor :issues)))

(test fault-startup-failure-disposes-resources-and-reports-causal-health
  (m24-with-temp-dir (directory)
    (let ((store (make-plugin-store :directory directory)))
      (let* ((platform (default-native-platform))
             (alpha (make-lifecycle-fault-plugin :alpha
                                                 :context-key :alpha/key))
             (beta (make-lifecycle-fault-plugin
                    :beta
                    :fail-on :start
                    :context-key :beta/key
                    :context-cleanup-effect-p nil)))
        (with-platform (platform)
          (unwind-protect
               (progn
                 (let ((kernel (make-kernel)))
                   (kernel-register-plugin kernel alpha)
                   (kernel-register-plugin kernel beta)
                   (let ((condition nil))
                     (handler-case (kernel-start kernel)
                       (error (caught) (setf condition caught)))
                     (is (not (null condition)))
                     (is (search "Synthetic start failure"
                                 (princ-to-string condition))))
                   (is (eq :stopped (kernel-state kernel)))
                   (is (eq :stopped (plugin-status alpha)))
                   (is (eq :failed (plugin-status beta)))
                   (is (not (context-has-p (kernel-context kernel) :alpha/key)))
                   (is (not (context-has-p (kernel-context kernel) :beta/key)))
                   (is (null (kernel-plugin-scope kernel :alpha)))
                   (is (null (kernel-plugin-scope kernel :beta)))
                   (%lifecycle-fault-assert-plugin-resources-cleaned alpha "alpha")
                   (let ((health (kernel-health-check kernel))
                         (beta-entry
                           (%lifecycle-fault-health-entry
                            (kernel-health-check kernel) :beta))
                         (issue (find :plugin-failed
                                      (getf (kernel-health-check kernel) :issues)
                                      :key (lambda (entry) (getf entry :issue))
                                      :test #'eq)))
                     (is (not (getf health :ok)))
                     (is (eq :unhealthy (getf beta-entry :health)))
                     (is (search "Synthetic start failure"
                                 (getf beta-entry :error)))
                     (is (not (null issue)))
                     (is (eq :beta (getf issue :plugin-id)))
                     (is (search "Synthetic start failure"
                                 (getf issue :message))))
                   (let* ((doctor (plugin-doctor store :kernel kernel))
                          (issue (%lifecycle-fault-doctor-issue doctor :beta)))
                     (is (not (getf doctor :ok)))
                     (is (not (null issue)))
                     (is (search "Synthetic start failure"
                                 (getf issue :message))))))
            (%lifecycle-fault-cleanup-artifacts (list alpha beta))))))))

(test fault-initialize-failure-disposes-resource-phase-scope
  (let* ((platform (default-native-platform))
         (plugin (make-lifecycle-fault-plugin
                  :initialize-failure
                  :resource-phase :initialize
                  :fail-on :initialize))
         (kernel (make-kernel)))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel plugin)
             (signals error (kernel-start kernel))
             (is (eq :stopped (kernel-state kernel)))
             (is (eq :failed (plugin-status plugin)))
             (is (null (kernel-plugin-scope kernel :initialize-failure)))
             (%lifecycle-fault-assert-plugin-resources-cleaned
              plugin "initialize-failure")
             (let* ((health (kernel-health-check kernel))
                    (entry (%lifecycle-fault-health-entry
                            health :initialize-failure)))
               (is (not (getf health :ok)))
               (is (eq :unhealthy (getf entry :health)))
               (is (search "Synthetic initialize failure"
                           (getf entry :error)))
               (is (some (lambda (issue)
                           (and (eq :initialize-failure
                                    (getf issue :plugin-id))
                                (eq :plugin-failed (getf issue :issue))))
                         (getf health :issues)))))
        (%lifecycle-fault-cleanup-artifacts (list plugin))))))

(test fault-startup-rollback-disposes-resources-when-stop-fails
  (let* ((platform (default-native-platform))
         (alpha (make-lifecycle-fault-plugin :alpha :fail-on :stop))
         (beta (make-lifecycle-fault-plugin :beta :fail-on :start))
         (kernel (make-kernel)))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel alpha)
             (kernel-register-plugin kernel beta)
             (signals error (kernel-start kernel))
             (is (eq :stopped (kernel-state kernel)))
             (is (eq :started (plugin-status alpha)))
             (is (eq :failed (plugin-status beta)))
             (is (null (kernel-plugin-scope kernel :alpha)))
             (is (null (kernel-plugin-scope kernel :beta)))
             (%lifecycle-fault-assert-plugin-resources-cleaned alpha "alpha")
             (%lifecycle-fault-assert-plugin-resources-cleaned beta "beta"))
        (%lifecycle-fault-cleanup-artifacts (list alpha beta))))))

(test fault-kernel-stop-failure-disposes-resources-and-preserves-error
  (let* ((platform (default-native-platform))
         (alpha (make-lifecycle-fault-plugin
                 :alpha
                 :provided-services '((:id :alpha/service :value :alpha))))
         (beta (make-lifecycle-fault-plugin
                :beta
                :fail-on :stop
                :provided-services '((:id :beta/service :value :beta))))
         (kernel (make-kernel)))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel alpha)
             (kernel-register-plugin kernel beta)
             (kernel-start kernel)
             (%lifecycle-fault-assert-resource-active
              (lifecycle-fault-plugin-latest-resource alpha) "alpha")
             (%lifecycle-fault-assert-resource-active
              (lifecycle-fault-plugin-latest-resource beta) "beta")
             (is (eq :started (plugin-status beta)))
             (let ((condition nil))
               (handler-case (kernel-stop kernel)
                 (kernel-stop-error (caught) (setf condition caught)))
               (is (not (null condition)))
               (when condition
                 (is (= 1 (length (kernel-stop-error-errors condition))))))
             (is (eq :stopped (kernel-state kernel)))
             (is (eq :stopped (plugin-status alpha)))
             (is (eq :started (plugin-status beta)))
             (is (null (kernel-plugin-scope kernel :alpha)))
             (is (null (kernel-plugin-scope kernel :beta)))
             (is (null (service-registry-find
                        (kernel-service-registry kernel) :alpha/service)))
             (is (null (service-registry-find
                        (kernel-service-registry kernel) :beta/service)))
             (%lifecycle-fault-assert-plugin-resources-cleaned alpha "alpha")
             (%lifecycle-fault-assert-plugin-resources-cleaned beta "beta"))
        (%lifecycle-fault-cleanup-artifacts (list alpha beta))))))

(test fault-unload-stop-failure-preserves-resources-and-retry-cleans
  (let* ((platform (default-native-platform))
         (plugin (make-lifecycle-fault-plugin
                  :alpha
                  :fail-on :stop
                  :fail-attempts '(1)
                  :context-key :alpha/key))
         (kernel (make-kernel))
         (resource nil))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel plugin)
             (kernel-start kernel)
             (setf resource (lifecycle-fault-plugin-latest-resource plugin))
             (%lifecycle-fault-assert-resource-active resource "alpha")
             (is (eq :started (context-get (kernel-context kernel) :alpha/key)))
             (signals plugin-unload-error
               (kernel-unload-plugin kernel :alpha))
             (is (eq plugin (kernel-find-plugin kernel :alpha)))
             (is (eq :started (plugin-status plugin)))
             (is (eq :failed
                     (plugin-transaction-status
                      (car (last (kernel-transactions kernel))))))
             (%lifecycle-fault-assert-resource-active resource "alpha")
             (is (eq :started (context-get (kernel-context kernel) :alpha/key)))
             (is (eq plugin (kernel-unload-plugin kernel :alpha)))
             (is (eq :unregistered (plugin-status plugin)))
             (is (null (kernel-find-plugin kernel :alpha)))
             (%lifecycle-fault-assert-resource-cleaned resource "alpha")
             (is (not (context-has-p (kernel-context kernel) :alpha/key)))
             (is (eq :committed
                     (plugin-transaction-status
                      (car (last (kernel-transactions kernel)))))))
        (%lifecycle-fault-cleanup-artifacts (list plugin))))))

(test fault-replace-start-failure-disposes-new-resources-and-restores-old
  (let* ((platform (default-native-platform))
         (old (make-lifecycle-fault-plugin
               :alpha
               :context-key :alpha/owner
               :provided-services '((:id :alpha/service :value :old))))
         (new (make-lifecycle-fault-plugin
               :alpha
               :fail-on :start
               :context-key :alpha/owner
               :provided-services '((:id :alpha/service :value :new))))
         (kernel (make-kernel))
         (old-resource nil)
         (new-resource nil)
         (restored-resource nil))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel old)
             (kernel-start kernel)
             (setf old-resource (lifecycle-fault-plugin-latest-resource old))
             (%lifecycle-fault-assert-resource-active old-resource "old initial")
             (signals plugin-replace-error
               (kernel-replace-plugin kernel :alpha new))
             (setf new-resource (lifecycle-fault-plugin-latest-resource new)
                   restored-resource (lifecycle-fault-plugin-latest-resource old))
             (is (kernel-running-p kernel) "kernel should remain running")
             (is (eq :started (plugin-status old)))
             (is (eq :failed (plugin-status new)))
             (is (eq old (kernel-find-plugin kernel :alpha)))
             (is (eq :old (service-registry-resolve
                           (kernel-service-registry kernel) :alpha/service)))
             (is (eq :started (context-get (kernel-context kernel) :alpha/owner)))
             (is (eq :rolled-back
                     (plugin-transaction-status
                      (car (last (kernel-transactions kernel))))))
             (%lifecycle-fault-assert-resource-cleaned old-resource "old stopped")
             (%lifecycle-fault-assert-resource-cleaned new-resource "new failed")
             (is (not (eq old-resource restored-resource)))
             (%lifecycle-fault-assert-resource-active
              restored-resource "old restored")
             (is (= 1 (length
                       (lifecycle-fault-plugin-active-resources old))))
             (is (null (lifecycle-fault-plugin-active-resources new)))
             (is (getf (kernel-health-check kernel) :ok)))
        (%lifecycle-fault-cleanup-artifacts (list old new))))))

(test fault-replace-rollback-restart-failure-reports-health-and-doctor
  (m24-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory directory))
           (platform (default-native-platform))
           (old (make-lifecycle-fault-plugin
                 :alpha
                 :fail-on :start
                 :fail-attempts '(2)))
           (new (make-lifecycle-fault-plugin :alpha :fail-on :start))
           (kernel (make-kernel)))
      (with-platform (platform)
        (unwind-protect
             (progn
               (kernel-register-plugin kernel old)
               (kernel-start kernel)
               (signals plugin-replace-error
                 (kernel-replace-plugin kernel :alpha new))
               (is (eq :failed (plugin-status old)))
               (is (eq :failed (plugin-status new)))
               (is (eq old (kernel-find-plugin kernel :alpha)))
               (is (kernel-running-p kernel))
               (is (eq :rollback-failed
                       (plugin-transaction-status
                        (car (last (kernel-transactions kernel))))))
               (is (null (kernel-plugin-scope kernel :alpha)))
               (%lifecycle-fault-assert-plugin-resources-cleaned old "old")
               (%lifecycle-fault-assert-plugin-resources-cleaned new "new")
               (let* ((health (kernel-health-check kernel))
                      (entry (%lifecycle-fault-health-entry health :alpha))
                      (issue (find :plugin-failed (getf health :issues)
                                   :key (lambda (item)
                                          (getf item :issue))
                                   :test #'eq)))
                 (is (not (getf health :ok)))
                 (is (eq :unhealthy (getf entry :health)))
                 (is (search "Synthetic start failure"
                             (getf entry :error)))
                 (is (not (null issue)))
                 (is (search "Synthetic start failure"
                             (getf issue :message))))
               (let* ((doctor (plugin-doctor store :kernel kernel))
                      (issue (%lifecycle-fault-doctor-issue doctor :alpha)))
                 (is (not (getf doctor :ok)))
                 (is (not (null issue)))
                 (is (search "Synthetic start failure"
                             (getf issue :message)))))
          (%lifecycle-fault-cleanup-artifacts (list old new)))))))

(test fault-service-disappearance-cleans-waiting-and-recovers-degraded
  (let* ((platform (default-native-platform))
         (provider (make-lifecycle-fault-plugin
                    :provider
                    :provided-services '((:id :research/data :value :v1))))
         (required (make-lifecycle-fault-plugin
                    :required
                    :required-service-injections '(:research/data)
                    :context-key :required/key))
         (optional (make-lifecycle-fault-plugin
                    :optional
                    :optional-service-injections '(:research/data)))
         (replacement nil)
         (kernel (make-kernel)))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel provider)
             (kernel-register-plugin kernel required)
             (kernel-register-plugin kernel optional)
             (kernel-start kernel)
             (is (eq :started (plugin-status provider)))
             (is (eq :started (plugin-status required)))
             (is (eq :started (plugin-status optional)))
             (let ((provider-resource
                     (lifecycle-fault-plugin-latest-resource provider))
                   (required-resource
                     (lifecycle-fault-plugin-latest-resource required))
                   (optional-resource
                     (lifecycle-fault-plugin-latest-resource optional)))
               (%lifecycle-fault-assert-resource-active
                provider-resource "provider")
               (%lifecycle-fault-assert-resource-active
                required-resource "required")
               (%lifecycle-fault-assert-resource-active
                optional-resource "optional")
               (is (getf (kernel-health-check kernel) :ok))
               (kernel-unload-plugin kernel :provider)
               (is (eq :unregistered (plugin-status provider)))
               (is (eq :waiting (plugin-status required)))
               (is (eq :degraded (plugin-status optional)))
               (%lifecycle-fault-assert-resource-cleaned
                provider-resource "provider")
               (%lifecycle-fault-assert-resource-cleaned
                required-resource "required")
               (%lifecycle-fault-assert-resource-active
                optional-resource "optional")
               (is (null (kernel-plugin-scope kernel :required)))
               (is (not (context-has-p (kernel-context kernel) :required/key)))
               (let* ((health (kernel-health-check kernel))
                      (required-entry
                        (%lifecycle-fault-health-entry health :required))
                      (optional-entry
                        (%lifecycle-fault-health-entry health :optional))
                      (issue (find :waiting-for-services
                                   (getf health :issues)
                                   :key (lambda (item) (getf item :issue))
                                   :test #'eq)))
                 (is (not (getf health :ok)))
                 (is (member :required (getf health :waiting-plugins)))
                 (is (member :optional (getf health :degraded-plugins)))
                 (is (eq :waiting (getf required-entry :status)))
                 (is (eq :degraded (getf required-entry :health)))
                 (is (not (null (getf required-entry :waiting-reasons))))
                 (is (not (null (find :degraded-services
                                      (getf health :issues)
                                      :key (lambda (item)
                                             (getf item :issue))
                                      :test #'eq))))
                 (is (not (null issue)))
                 (is (eq :degraded (getf optional-entry :health))))
               (setf replacement
                     (make-lifecycle-fault-plugin
                      :provider
                      :provided-services
                      '((:id :research/data :value :v2))))
               (kernel-register-plugin kernel replacement)
                 (kernel-start-plugin kernel :provider)
                 (is (eq :started (plugin-status replacement)))
                 (is (eq :started (plugin-status required)))
                 (is (eq :started (plugin-status optional)))
                 (%lifecycle-fault-assert-resource-active
                  (lifecycle-fault-plugin-latest-resource replacement)
                  "replacement provider")
                 (%lifecycle-fault-assert-resource-active
                  (lifecycle-fault-plugin-latest-resource required)
                  "restarted required")
                 (%lifecycle-fault-assert-resource-active
                  optional-resource "recovered optional")
                 (is (getf (kernel-health-check kernel) :ok))
                 (kernel-stop kernel)
                 (is (eq :stopped (kernel-state kernel)))
                 (%lifecycle-fault-assert-plugin-resources-cleaned
                  replacement "replacement provider")
                 (%lifecycle-fault-assert-plugin-resources-cleaned
                  required "required")
                 (%lifecycle-fault-assert-plugin-resources-cleaned
                  optional "optional")))
        (%lifecycle-fault-cleanup-artifacts
         (list provider required optional replacement))))))

(test fault-provider-stop-failure-restores-consumer-and-clears-on-retry
  (let* ((platform (default-native-platform))
         (provider (make-lifecycle-fault-plugin
                    :provider
                    :provided-services '((:id :consumer/service :value :v1))
                    :fail-on :stop
                    :fail-attempts '(1)))
         (consumer (make-lifecycle-fault-plugin
                    :consumer
                    :required-service-injections '(:consumer/service)
                    :context-key :consumer/key))
         (kernel (make-kernel))
         (provider-resource nil)
         (consumer-resource nil)
         (restored-consumer-resource nil))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel provider)
             (kernel-register-plugin kernel consumer)
             (kernel-start kernel)
             (setf provider-resource
                   (lifecycle-fault-plugin-latest-resource provider)
                   consumer-resource
                   (lifecycle-fault-plugin-latest-resource consumer))
             (%lifecycle-fault-assert-resource-active
              provider-resource "provider")
             (%lifecycle-fault-assert-resource-active
              consumer-resource "consumer")
             (signals error (kernel-stop-plugin kernel :provider))
             (setf restored-consumer-resource
                   (lifecycle-fault-plugin-latest-resource consumer))
             (is (eq :started (plugin-status provider)))
             (is (eq :started (plugin-status consumer)))
             (is (eq :started (context-get (kernel-context kernel)
                                           :consumer/key)))
             (is (eq :v1 (service-registry-resolve
                          (kernel-service-registry kernel)
                          :consumer/service)))
             (%lifecycle-fault-assert-resource-active
              provider-resource "provider after stop failure")
             (%lifecycle-fault-assert-resource-cleaned
              consumer-resource "stopped consumer")
             (is (not (eq consumer-resource restored-consumer-resource)))
             (%lifecycle-fault-assert-resource-active
              restored-consumer-resource "restored consumer")
             (is (eq :started (plugin-status consumer)))
             (is (getf (kernel-health-check kernel) :ok))
             (kernel-stop-plugin kernel :provider)
             (is (eq :stopped (plugin-status provider)))
             (is (eq :waiting (plugin-status consumer)))
             (is (null (service-registry-find
                        (kernel-service-registry kernel)
                        :consumer/service)))
             (is (not (context-has-p (kernel-context kernel) :consumer/key)))
             (%lifecycle-fault-assert-resource-cleaned
              provider-resource "provider stopped")
             (%lifecycle-fault-assert-resource-cleaned
              restored-consumer-resource "waiting consumer")
             (let* ((health (kernel-health-check kernel))
                    (issue (find :waiting-for-services
                                 (getf health :issues)
                                 :key (lambda (item) (getf item :issue))
                                 :test #'eq)))
               (is (not (getf health :ok)))
               (is (not (null issue)))
               (is (eq :consumer (getf issue :plugin-id)))))
        (%lifecycle-fault-cleanup-artifacts (list provider consumer))))))

(test fault-provider-stop-failure-consumer-restart-failure-reports-health
  (m24-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory directory))
           (platform (default-native-platform))
           (provider (make-lifecycle-fault-plugin
                      :provider
                      :provided-services '((:id :restart/service :value :v1))
                      :fail-on :stop
                      :fail-attempts '(1)))
           (consumer (make-lifecycle-fault-plugin
                      :consumer
                      :required-service-injections '(:restart/service)
                      :fail-on :start
                      :fail-attempts '(2)
                      :context-key :consumer/key))
           (kernel (make-kernel)))
      (with-platform (platform)
        (unwind-protect
             (progn
               (kernel-register-plugin kernel provider)
               (kernel-register-plugin kernel consumer)
               (kernel-start kernel)
               (%lifecycle-fault-assert-resource-active
                (lifecycle-fault-plugin-latest-resource provider)
                "provider")
               (%lifecycle-fault-assert-resource-active
                (lifecycle-fault-plugin-latest-resource consumer)
                "consumer")
               (signals error (kernel-stop-plugin kernel :provider))
               (is (eq :started (plugin-status provider)))
               (is (eq :failed (plugin-status consumer)))
               (is (null (kernel-plugin-scope kernel :consumer)))
               (%lifecycle-fault-assert-resource-active
                (lifecycle-fault-plugin-latest-resource provider)
                "provider after stop failure")
               (%lifecycle-fault-assert-plugin-resources-cleaned
                consumer "consumer")
               (let* ((health (kernel-health-check kernel))
                      (entry (%lifecycle-fault-health-entry health :consumer))
                      (issue (find :plugin-failed (getf health :issues)
                                   :key (lambda (item) (getf item :issue))
                                   :test #'eq)))
                 (is (not (getf health :ok)))
                 (is (eq :unhealthy (getf entry :health)))
                 (is (search "Synthetic start failure"
                             (getf entry :error)))
                 (is (not (null issue)))
                 (is (eq :consumer (getf issue :plugin-id))))
               (let* ((doctor (plugin-doctor store :kernel kernel))
                      (issue (%lifecycle-fault-doctor-issue doctor :consumer)))
                 (is (not (getf doctor :ok)))
                 (is (not (null issue)))
                 (is (search "Synthetic start failure"
                             (getf issue :message))))
               (kernel-stop kernel)
               (is (eq :stopped (kernel-state kernel)))
               (%lifecycle-fault-assert-resource-cleaned
                (lifecycle-fault-plugin-latest-resource provider)
                "provider stopped")
               (%lifecycle-fault-assert-plugin-resources-cleaned
                provider "provider")
               (%lifecycle-fault-assert-plugin-resources-cleaned
                consumer "consumer"))
          (%lifecycle-fault-cleanup-artifacts (list provider consumer)))))))
(test fault-bootstrap-startup-failure-cleans-resources-and-reports-health
  (let* ((platform (default-native-platform))
         (alpha (make-lifecycle-fault-plugin :alpha))
         (beta (make-lifecycle-fault-plugin :beta :fail-on :start))
         (host (ailh-boot:make-bootstrap-host))
         (kernel (ailh-boot:bootstrap-host-kernel host)))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel alpha)
             (kernel-register-plugin kernel beta)
             (let ((condition nil))
               (handler-case (ailh-boot:bootstrap-start host)
                 (ailh-boot:bootstrap-fail-fast-error (caught)
                   (setf condition caught)))
               (is (not (null condition))))
             (is (eq :failed (ailh-boot:bootstrap-host-state host)))
             (is (eq :stopped (kernel-state kernel)))
             (is (eq :stopped (plugin-status alpha)))
             (is (eq :failed (plugin-status beta)))
             (is (null (kernel-plugin-scope kernel :alpha)))
             (is (null (kernel-plugin-scope kernel :beta)))
             (%lifecycle-fault-assert-plugin-resources-cleaned alpha "alpha")
             (%lifecycle-fault-assert-plugin-resources-cleaned beta "beta")
             (let* ((health (ailh-boot:bootstrap-host-health host))
                    (entry (%lifecycle-fault-health-entry
                            (getf health :kernel-health) :beta)))
               (is (not (getf health :ok)))
               (is (eq :unhealthy (getf entry :health)))
               (is (search "Synthetic start failure"
                           (getf entry :error)))
               (is (some (lambda (issue)
                           (and (eq :beta (getf issue :plugin-id))
                                (eq :plugin-failed (getf issue :issue))))
                         (getf (getf health :kernel-health) :issues)))))
        (handler-case (ailh-boot:bootstrap-shutdown host)
          (error () nil))
        (%lifecycle-fault-cleanup-artifacts (list alpha beta))))))

(test fault-bootstrap-shutdown-stop-failure-disposes-resources
  (let* ((platform (default-native-platform))
         (alpha (make-lifecycle-fault-plugin :alpha))
         (beta (make-lifecycle-fault-plugin
                :beta
                :fail-on :stop
                :fail-attempts '(1)))
         (host (ailh-boot:make-bootstrap-host))
         (kernel (ailh-boot:bootstrap-host-kernel host)))
    (with-platform (platform)
      (unwind-protect
           (progn
             (kernel-register-plugin kernel alpha)
             (kernel-register-plugin kernel beta)
             (ailh-boot:bootstrap-start host)
             (is (eq :started (ailh-boot:bootstrap-host-state host)))
             (let ((condition nil))
               (handler-case (ailh-boot:bootstrap-shutdown host)
                 (kernel-stop-error (caught) (setf condition caught)))
               (is (not (null condition))))
             (is (eq :shutdown (ailh-boot:bootstrap-host-state host)))
             (is (not (kernel-running-p kernel)))
             (is (null (kernel-plugin-scope kernel :alpha)))
             (is (null (kernel-plugin-scope kernel :beta)))
             (%lifecycle-fault-assert-plugin-resources-cleaned alpha "alpha")
             (%lifecycle-fault-assert-plugin-resources-cleaned beta "beta"))
        (handler-case (ailh-boot:bootstrap-shutdown host)
          (error () nil))
        (%lifecycle-fault-cleanup-artifacts (list alpha beta))))))
