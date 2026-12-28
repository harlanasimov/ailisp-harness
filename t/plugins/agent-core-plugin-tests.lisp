(in-package #:ailh-tests)

(in-suite :ailh-agent-plugins)

(defun agent-write-profile (directory name workspace &key (bundles '(:core-base))
                                                       (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :configuration (:workspace-root ~S :workspace-directory ~S) :bundles ~S :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) bundles plugins))
    path))

(defun agent-build-host (directory profile &key provider-responses)
  (let* ((resolved
           (test-compose-bootstrap-profile
            :profile-path profile
            :base-directory directory
            :schema-domain :profile))
         (tree (test-bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (sink (make-recording-diagnostics))
         (provider (and provider-responses
                        (make-fake-provider :id :fake
                                            :responses provider-responses))))
    (setf (context-diagnostics-sink context) sink)
    (when provider
      (install-provider-registry
       context (make-provider-registry :providers (list provider))))
    (list :resolved resolved
          :tree tree
          :context context
          :sink sink
          :provider provider
          :host (test-make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree))))

(defun agent-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defclass agent-mock-runtime ()
  ((run-calls :initform '()
              :accessor agent-mock-runtime-run-calls))
  (:documentation "Protocol-only runtime used to verify loop delegation."))

(defmethod agent-runtime-run ((runtime agent-mock-runtime)
                              &key max-turns hooks cancellation-token
                                (initial-turn 1))
  (declare (ignore hooks cancellation-token))
  (push (list :max-turns max-turns :initial-turn initial-turn)
        (agent-mock-runtime-run-calls runtime))
  :mock-protocol-result)

(defclass agent-mock-agent-loop (ailh-agent-runtime:agent-loop)
  ((build-calls :initform '()
                :accessor agent-mock-agent-loop-build-calls)
   (run-calls :initform '()
              :accessor agent-mock-agent-loop-run-calls)
   (last-runtime :initform nil
                 :accessor agent-mock-agent-loop-last-runtime))
  (:documentation "Alternate agent loop that returns a protocol-only runtime."))

(defmethod ailh-agent-runtime:agent-loop-build-runtime ((loop agent-mock-agent-loop)
                                                        &rest arguments)
  (push (copy-list arguments) (agent-mock-agent-loop-build-calls loop))
  (let ((runtime (make-instance 'agent-mock-runtime)))
    (setf (agent-mock-agent-loop-last-runtime loop) runtime)
    runtime))

(defmethod ailh-agent-runtime:agent-loop-run ((loop agent-mock-agent-loop) runtime
                                              &key max-turns hooks cancellation-token
                                                (initial-turn 1))
  (declare (ignore runtime hooks cancellation-token))
  (push (list :max-turns max-turns :initial-turn initial-turn)
        (agent-mock-agent-loop-run-calls loop))
  (make-instance 'agent-run-result
                 :stop-reason :completed
                 :turns 1
                 :final-message (make-assistant-message "mock loop final")
                 :last-response :mock-response))

(test agent-core-plugin-catalog-config-and-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (base (ailh-boot:core-plugin-bundle-assembly catalog
                                                      :bundles '(:core-base)))
         (agent-registry
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/agent-registry))
         (agent-loop
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/agent-loop))
         (run-manager
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/run-manager)))
    (is (= 53 (length descriptor-ids)))
    (dolist (id '(:core/agent-registry :core/agent-loop :core/run-manager))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 35 (length (getf base :plugin-ids))))
    (is (equal '(:core/model-gateway :core/agent-registry :core/agent-loop
                 :core/run-manager :core/workspace :core/task)
               (last (getf base :plugin-ids) 6)))
    (dolist (descriptor (list agent-registry agent-loop run-manager))
      (is (string= "ailh-agent-runtime"
                   (ailh-kernel:plugin-descriptor-system descriptor))))
    (is (string= "AILH-AGENT-RUNTIME:MAKE-AGENT-REGISTRY-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory agent-registry)))
    (is (equal '((:id :agent-registry :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services
                agent-registry)))
    (is (string= "AILH-AGENT-RUNTIME:MAKE-AGENT-LOOP-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory agent-loop)))
    (is (equal '((:id :agent-loop :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services agent-loop)))
    (is (string= "AILH-AGENT-RUNTIME:MAKE-RUN-MANAGER-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory run-manager)))
    (is (equal '((:id :agent-registry :contract-version "1.0")
                 (:id :agent-loop :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-services
                run-manager)))
    (is (equal '((:id :persistence-service :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-optional-services
                run-manager)))
    (is (equal '((:id :run-manager :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services
                run-manager)))
    (is (typep (ailh-agent-runtime:make-agent-loop-core-plugin)
               'ailh-agent-runtime:agent-loop-core-plugin))
    (is (typep (ailh-agent-runtime:make-agent-registry-core-plugin)
               'ailh-agent-runtime:agent-registry-core-plugin))
    (is (typep (ailh-agent-runtime:make-run-manager-core-plugin)
               'ailh-agent-runtime:run-manager-core-plugin))
    (let ((loop-plugin (ailh-agent-runtime:make-agent-loop-core-plugin)))
      (is (null (plugin-config-value loop-plugin :default-max-turns))))
    (signals invalid-plugin-config-value
      (ailh-agent-runtime:make-agent-loop-core-plugin :default-max-turns 0))
    (signals invalid-agent-configuration
      (ailh-agent-runtime:make-agent-loop-core-plugin :loop 42))
    (signals agent-definition-invalid
      (ailh-agent-runtime:make-agent-registry-core-plugin :registry 42))))

(test agent-core-plugins-services-and-runtime
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf profile
            (agent-write-profile directory "agent-core.sexp" workspace
                                 :bundles '(:core-base)))
      (unwind-protect
           (let* ((fixture (agent-build-host directory profile))
                  (context (getf fixture :context))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report (test-activate-plugin-tree host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (agent-loop
                      (ailh-kernel:service-registry-resolve
                       services :agent-loop))
                    (agent-registry
                      (ailh-kernel:service-registry-resolve
                       services :agent-registry))
                    (manager
                      (ailh-kernel:service-registry-resolve
                       services :run-manager)))
               (is (typep agent-loop 'ailh-agent-runtime:default-agent-loop))
               (is (typep agent-registry 'ailh-agent-runtime:agent-registry))
               (is (typep manager 'ailh-agent-runtime:run-manager))
               (is (eq agent-registry (ailh-agent-runtime:run-manager-registry manager)))
               (is (eq agent-loop (ailh-agent-runtime:run-manager-agent-loop manager)))
               (is (eq agent-loop
                       (context-resolve-service context :agent-loop)))
               (is (eq agent-registry
                       (context-resolve-service context :agent-registry)))
               (is (eq manager
                       (context-resolve-service context :run-manager)))
               (let ((health (ailh-boot:bootstrap-host-health host)))
                 (is (getf health :ok))
                 (dolist (entry (getf (getf health :kernel-health) :plugins))
                   (is (eq :healthy (getf entry :health)))))
               (let ((entries (recording-diagnostics-entries sink)))
                 (dolist (service-id '(:agent-registry :agent-loop :run-manager))
                   (is (some (lambda (entry)
                               (let ((data (getf entry :data)))
                                 (or (eq service-id (getf data :service-id))
                                     (member service-id
                                             (getf data :service-ids)
                                             :test #'eq))))
                             entries))))
               (setf runtime
                     (make-runtime
                      :context context
                      :service-registry services
                      :config
                      (make-runtime-config
                       :id "agent-runtime"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace))))
               (is (eq agent-registry (runtime-agent-registry runtime)))
               (is (eq manager (runtime-run-manager runtime)))
               (let ((agent (runtime-create-agent
                             runtime
                             :context context
                             :provider-id :fake
                             :model "fake-model"
                             :max-turns 1)))
                 (is (typep agent 'agent)))
               (kernel-stop-plugin kernel :core/run-manager)
               (is (null (ailh-kernel:service-registry-find
                          services :run-manager)))
               (is (not (context-service-present-p context :run-manager)))
               (is (not (null (ailh-kernel:service-registry-find
                               services :agent-loop))))
               (is (not (null (ailh-kernel:service-registry-find
                               services :agent-registry))))
               (kernel-start-plugin kernel :core/run-manager)
               (is (not (null (ailh-kernel:service-registry-find
                               services :run-manager))))
               (runtime-close runtime)
               (setf runtime nil)
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (dolist (id '(:agent-registry :agent-loop :run-manager))
                 (is (null (ailh-kernel:service-registry-find services id))))
               (dolist (id '(:agent-loop :agent-registry :run-manager))
                 (is (not (context-service-present-p context id))))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (agent-shutdown-host host)))))

(test agent-core-plugin-disabled-run-manager-fails-closed
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf profile
            (agent-write-profile
             directory "agent-disabled.sexp" workspace
             :bundles '(:core-base)
             :plugins
             "((:id :core/run-manager :plugin :core/run-manager :disabled t))"))
      (unwind-protect
           (let* ((fixture (agent-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (test-activate-plugin-tree host :start t)))
             (is (getf report :ok))
             (is (not (member :core/run-manager
                              (getf report :loaded-plugin-ids)
                              :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel)))
               (is (null (ailh-kernel:service-registry-find
                          services :run-manager)))
               (is (not (context-service-present-p context :run-manager)))
               (signals invalid-runtime-config
                 (make-runtime
                  :context context
                  :service-registry services
                  :config
                  (make-runtime-config
                   :id "agent-disabled-runtime"
                   :workspace-root (namestring workspace)
                   :workspace-directory (namestring workspace))))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (dolist (id '(:agent-registry :agent-loop))
                 (is (null (ailh-kernel:service-registry-find services id))))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (agent-shutdown-host host)))))

(test runtime-requires-agent-loop-service
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context)))
      (ensure-directories-exist workspace)
      (let ((config (runtime-config-from-profile-plist
                     (list :id "agent-loop-required"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace))
                     :base-directory directory
                     :id "agent-loop-required")))
        (signals invalid-runtime-config
          (make-runtime
           :context context
           :config config
           :service-registry
           (make-test-runtime-services
            context config
            :start-managers nil
            :agent-loop nil)))))))

(test runtime-requires-agent-registry-service
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context)))
      (ensure-directories-exist workspace)
      (let ((config (runtime-config-from-profile-plist
                     (list :id "agent-registry-required"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace))
                     :base-directory directory
                     :id "agent-registry-required")))
        (signals invalid-runtime-config
          (make-runtime
           :context context
           :config config
           :service-registry
           (make-test-runtime-services
            context config
            :start-managers nil
            :agent-registry nil)))))))

(test runtime-uses-agent-loop-service
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (agent-loop (make-instance 'agent-mock-agent-loop))
           (agent-registry (make-agent-registry))
           (runtime nil))
      (ensure-directories-exist workspace)
      (let ((config (runtime-config-from-profile-plist
                     (list :id "agent-loop-service"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace))
                     :base-directory directory
                     :id "agent-loop-service")))
        (unwind-protect
             (progn
               (setf runtime
                     (make-runtime
                      :context context
                      :config config
                      :service-registry
                      (make-test-runtime-services
                       context config
                       :start-managers nil
                       :agent-loop agent-loop
                       :agent-registry agent-registry)))
               (is (eq agent-registry (runtime-agent-registry runtime)))
               (is (eq agent-registry
                       (run-manager-registry (runtime-run-manager runtime))))
               (is (typep (runtime-run-manager runtime)
                          'ailh-agent-runtime:run-manager))
               (let* ((created
                        (runtime-create-agent
                         runtime
                         :provider-id :fake
                         :model "mock-model"
                         :event-log (make-session-log)
                         :system-prompt "Mock loop."
                         :max-turns 2))
                      (build-args
                        (first (agent-mock-agent-loop-build-calls agent-loop))))
                 (is (eq created
                         (agent-mock-agent-loop-last-runtime agent-loop)))
                 (is (not (typep created 'agent)))
                 (is (not (null build-args)))
                 (is (eq :fake (getf build-args :provider-id)))
                 (is (string= "mock-model" (getf build-args :model)))
                 (is (= 2 (getf build-args :max-turns)))))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))

(test agent-loop-protocol-and-alternate-loop-mount
  (let* ((runtime (make-instance 'agent-mock-runtime))
         (loop (ailh-agent-runtime:make-default-agent-loop :default-max-turns 5)))
    (is (eq :mock-protocol-result
            (ailh-agent-runtime:agent-loop-run loop runtime :initial-turn 2)))
    (is (equal '((:max-turns 5 :initial-turn 2))
               (agent-mock-runtime-run-calls runtime))))
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (mock-loop (make-instance 'agent-mock-agent-loop))
         (registry-plugin
           (ailh-agent-runtime:make-agent-registry-core-plugin))
         (loop-plugin
           (ailh-agent-runtime:make-agent-loop-core-plugin :loop mock-loop)))
    (setf (context-diagnostics-sink context) sink)
    (unwind-protect
         (progn
           (kernel-register-plugin kernel registry-plugin)
           (kernel-register-plugin kernel loop-plugin)
           (kernel-start kernel)
           (let* ((services (kernel-service-registry kernel))
                  (loop-service (service-registry-resolve
                                 services :agent-loop)))
             (is (eq mock-loop loop-service))
             (is (eq mock-loop (context-resolve-service context :agent-loop)))
             (is (eq (service-registry-resolve services :agent-registry)
                     (context-resolve-service context :agent-registry)))
             (kernel-stop-plugin kernel :core/agent-loop)
             (is (null (ailh-kernel:service-registry-find
                        (kernel-service-registry kernel) :agent-loop)))
             (is (not (context-service-present-p context :agent-loop)))))
      (ignore-errors (kernel-stop kernel))
      (ignore-errors (kernel-unload-plugin kernel :core/agent-loop))
      (ignore-errors (kernel-unload-plugin kernel :core/agent-registry)))))
