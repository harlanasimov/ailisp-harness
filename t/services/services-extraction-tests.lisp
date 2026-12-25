(in-package #:ailh-tests)

(in-suite :ailh-services)

;;; R5-04 services extraction

(test r504-application-service-auth-and-protocol-helpers
  (let* ((host (make-standalone-control-host :auth-token "r504-service-token"))
         (service (ailh-services:ensure-application-service host)))
    (is (typep service 'ailh-services:application-service))
    (is (string= "r504-service-token"
                 (ailh-services:application-service-auth-token service)))
    (is (= +control-protocol-version+
           (ailh-services:application-service-control-protocol-version service)))
    (is (= +control-protocol-version+
           (getf (ailh-services:application-service-capabilities service)
                 :protocol-version)))
    (let ((response (ailh-services:application-service-request
                     service :capabilities :params '())))
      (is (getf response :ok))
      (is (= +control-protocol-version+
             (getf (getf response :result) :protocol-version))))))

(test r504-services-facade-coerces-host-and-profile
  (let* ((host (make-standalone-control-host :auth-token "r504-coerce"))
         (from-host (ailh-services:ensure-application-service host))
         (context (make-context))
         (config (make-runtime-config
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services context config)))
         (profile (make-headless-profile
                   :id "r504-service"
                   :context context
                   :runtime runtime))
         (from-profile (ailh-services:ensure-application-service profile)))
    (is (eq host (ailh-services:application-service-host from-host)))
    (is (eq profile (ailh-services:application-service-profile from-profile)))
    (is (eq (headless-profile-runtime profile)
            (ailh-services:application-service-runtime from-profile)))))

;;; R5-06 public application service and query/command boundary

(test r506-control-query-and-command-method-classification
  (let* ((host (make-standalone-control-host :auth-token "r506-query-command"))
         (service (ailh-services:ensure-application-service host))
         (capabilities (ailh-services:application-service-capabilities service))
         (query (ailh-services:application-service-query-methods))
         (command (ailh-services:application-service-command-methods)))
    (is (member :snapshot query))
    (is (member :session/list query))
    (is (member :agent/prompt command))
    (is (member :session/create command))
    (is (null (intersection query command :test #'eq)))
    (is (null (set-difference (getf capabilities :methods)
                              (append query command)
                              :test #'eq)))
    (is (null (set-difference (append query command)
                              (getf capabilities :methods)
                              :test #'eq)))
    (is (equal query (getf capabilities :query-methods)))
    (is (equal command (getf capabilities :command-methods)))
    (dolist (method query)
      (is (ailh-services:application-service-query-method-p method))
      (is (not (ailh-services:application-service-command-method-p method))))
    (dolist (method command)
      (is (ailh-services:application-service-command-method-p method))
      (is (not (ailh-services:application-service-query-method-p method))))
    (is (not (ailh-services:application-service-query-method-p :human-command)))
    (is (not (ailh-services:application-service-command-method-p :human-command)))))

(test r506-human-commands-are-separated-from-query-operations
  (let* ((host (make-standalone-control-host :auth-token "r506-human-command"))
         (service (ailh-services:ensure-application-service host))
         (captured nil))
    (ailh-services:application-service-register-human-command
     service
     "status"
     :description "Show status."
     :usage "/status TEXT"
     :handler (lambda (arguments context)
                (setf captured (list arguments context))
                (list :action :none :output (format nil "status:~A" arguments))))
    (is (member "status"
                (ailh-services:application-service-human-command-names service)
                :test #'string=))
    (let ((descriptions
            (ailh-services:application-service-human-command-descriptions service)))
      (is (= 1 (length descriptions)))
      (is (string= "status" (getf (first descriptions) :name))))
    (is (ailh-services:application-service-find-human-command service "status"))
    (let ((parsed (ailh-services:application-service-parse-human-command
                   "/status ready now")))
      (is (string= "status" (getf parsed :name)))
      (is (string= "ready now" (getf parsed :arguments))))
    (let ((result
            (ailh-services:application-service-dispatch-human-command
             service "status" "ready" :context '(:session-id "s1"))))
      (is (string= "status:ready" (getf result :output)))
      (is (equal "ready" (first captured)))
      (is (string= "s1" (getf (second captured) :session-id))))
    (let* ((follow (control-host-follow host :after 0 :limit 16))
           (types (mapcar (lambda (event) (getf event :type))
                          (getf follow :events))))
      (is (member :human-command.started types))
      (is (member :human-command.finished types)))
    (let ((response (ailh-services:application-service-request
                     service :snapshot :params '())))
      (is (getf response :ok)))))

(test r507-service-owned-error-api-and-control-error-translation
  (is (eq :not-found
          (ailh-services:service-error-kind
           (make-condition 'ailh-services:service-unknown-session
                           :session-id "missing"))))
  (is (eq :not-found
          (ailh-services:service-error-kind
           (make-condition 'unknown-session :session-id "missing"))))
  (is (eq :error
          (ailh-services:service-error-kind
           (make-condition 'ailh-services:invalid-cli-arguments
                           :reason "bad arguments"))))
  (is (eq :unexpected
          (ailh-services:service-error-kind (make-condition 'simple-error
                                                            :format-control "boom"))))
  (let* ((host (make-standalone-control-host :event-limit 1 :auth-token "r507-resync"))
         (service (ailh-services:ensure-application-service host)))
    (ailh-services:application-service-emit service :test.r507-one nil)
    (ailh-services:application-service-emit service :test.r507-two nil)
    (let ((condition
            (handler-case
                (progn
                  (ailh-services:application-service-follow
                   service :after 0 :limit 8)
                  nil)
              (ailh-services:service-control-resync-required (caught) caught))))
      (is (not (null condition)))
      (is (eq :resync-required
              (ailh-services:service-control-error-code condition)))
      (is (search "fresh snapshot"
                  (ailh-services:service-control-error-reason condition)))))
  (let ((condition
          (handler-case
              (progn
                (ailh-services:application-service-connect-control-client
                 :host "example.com" :port 1234 :token "r507-token")
                nil)
            (ailh-services:service-control-client-transport-error (caught) caught))))
    (is (not (null condition)))
    (is (eq :transport-error
            (ailh-services:service-control-error-code condition)))
    (is (plusp (length
                (ailh-services:service-control-error-reason condition))))))

;;; application service facade and adapter split

(test application-service-resolves-host-services-and-adapters
  (let* ((context (make-context))
         (config (make-runtime-config
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services context config)))
         (profile (make-headless-profile
                   :id "adapter-profile"
                   :context context
                   :runtime runtime))
         (host (headless-profile-bootstrap-host profile))
         (captured-token nil))
    (unwind-protect
         (progn
           (ailh-boot:bootstrap-register-service
            host :host/control-host-factory
            :value (lambda (&key auth-token)
                     (setf captured-token auth-token)
                     (make-standalone-control-host :auth-token auth-token))
            :contract-version "1.0"
            :replace t)
           (let* ((service (ailh-services:make-profile-application-service
                            profile :auth-token "host-token"))
                  (control-host (ailh-services:application-service-host service)))
             (is (string= "host-token" captured-token))
             (is (typep control-host 'control-host))
             (is (string= "host-token"
                          (ailh-services:application-service-auth-token service))))
           (let ((memory (ailh-application:application-make-session-backend nil))
                 (file (ailh-application:application-make-session-backend
                        (uiop:temporary-directory))))
             (is (ailh-application:application-session-backend-p memory))
             (is (ailh-application:application-session-backend-p file)))
           (is (ailh-application:application-unknown-session-p
                (make-condition 'unknown-session :session-id "missing")))
           (is (not (ailh-application:application-unknown-session-p
                     (make-condition 'simple-error :format-control "not-session")))))
      (ignore-errors (runtime-close (headless-profile-runtime profile)))
      (ignore-errors (ailh-boot:bootstrap-shutdown host)))))

(test r504-service-profile-recomposition-uses-profile-provider-rows
  (let ((profile nil)
        (recomposed nil))
    (unwind-protect
         (progn
           (setf profile
                 (load-headless-profile nil
                                        :composition :headless
                                        :session-directory nil))
           (install-provider-registry
            (headless-profile-context profile)
            (make-provider-registry
             :providers
             (list (make-fake-provider :id :caller-injected
                                       :responses '("injected")))))
           (multiple-value-bind (new-profile owned-runtime)
               (ailh-services:resolve-service-profile
                (list :permission-mode :read-only)
                profile)
             (declare (ignore owned-runtime))
             (setf recomposed new-profile)
             (is (not (eq profile new-profile)))
             (let* ((context (headless-profile-context new-profile))
                    (provider
                      (handler-case
                          (provider-registry-find
                           (context-provider-registry context)
                           :caller-injected)
                        (provider-registry-missing () nil))))
               (is (not (eq (headless-profile-context profile) context)))
               (is (null provider)
                   "recomposition must not copy externally injected providers")
               (is (eq :read-only
                       (runtime-config-sandbox-mode
                        (runtime-config
                         (headless-profile-runtime new-profile))))))))
      (when recomposed
        (ailh-kernel:with-cleanup-errors-ignored
          (runtime-close (headless-profile-runtime recomposed)))
        (ailh-kernel:with-cleanup-errors-ignored
          (ailh-boot:bootstrap-shutdown
           (headless-profile-bootstrap-host recomposed))))
      (when profile
        (ailh-kernel:with-cleanup-errors-ignored
          (runtime-close (headless-profile-runtime profile)))
        (ailh-kernel:with-cleanup-errors-ignored
          (ailh-boot:bootstrap-shutdown
           (headless-profile-bootstrap-host profile)))))))

(test service-ingest-media-attachments-preserves-invalid-argument-errors
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (bad-image (merge-pathnames "bad.png" workspace))
           (store (make-attachment-store))
           config)
      (ensure-directories-exist workspace)
      (m24-write-file bad-image "not a png")
      (setf config (make-runtime-config
                    :workspace-root workspace
                    :workspace-directory workspace))
      (let ((condition
              (handler-case
                  (progn
                    (ailh-services:service-ingest-media-attachments
                     store (list "bad.png") nil config)
                    nil)
                (ailh-services:invalid-cli-arguments (caught) caught))))
        (is (not (null condition)))
        (is (search "Attachment bad.png rejected:"
                    (ailh-services:cli-error-reason condition)))))))

;;; bootstrap-host entrypoint resolution and public inspect/diagnostics

(test bootstrap-host-application-service-inspect-and-diagnostics
  (let* ((profile (load-headless-profile nil
                                        :composition :headless
                                        :session-directory nil))
         (host (headless-profile-bootstrap-host profile))
         (service (ailh-services:make-profile-application-service profile)))
    (unwind-protect
         (progn
           (let ((direct (ailh-services:ensure-application-service host)))
             (is (typep direct 'ailh-services:application-service))
             (is (eq host (ailh-services:application-service-bootstrap-host direct)))
             (is (eq (headless-profile-runtime profile)
                     (ailh-services:application-service-runtime direct)))
             (is (= +control-protocol-version+
                    (ailh-services:application-service-control-protocol-version
                     direct))))
           (dolist (method '(:inspect/plugin-tree :inspect/plugin-composition
                             :inspect/service-providers
                             :inspect/waiting-reasons :inspect/effective-config
                             :inspect/health))
             (let ((response (ailh-services:application-service-request
                              service method)))
               (is (getf response :ok)
                   "inspect method ~S failed: ~S" method response)
               (if (eq method :inspect/waiting-reasons)
                   (is (listp (getf response :result)))
                   (is (not (null (getf response :result)))))))
           (let* ((diagnostics
                    (ailh-services:application-service-diagnostics service))
                  (report
                    (ailh-services:application-service-diagnostics-report service))
                  (dump (ailh-services:application-service-dump-config-data service))
                  (health (ailh-services:application-service-health-report service)))
             (is (getf diagnostics :plugin-tree))
             (is (getf diagnostics :plugin-composition))
             (is (listp (getf diagnostics :service-providers)))
             (is (listp (getf diagnostics :waiting-reasons)))
             (is (getf diagnostics :effective-config))
             (is (getf diagnostics :bootstrap-health))
             (is (getf diagnostics :bootstrap-diagnostics))
             (is (equal (getf diagnostics :plugin-tree)
                        (getf report :plugin-tree)))
             (is (equal (getf diagnostics :plugin-composition)
                        (getf report :plugin-composition)))
             (is (equal (getf diagnostics :service-providers)
                        (getf report :service-providers)))
             (is (equal (getf diagnostics :waiting-reasons)
                        (getf report :waiting-reasons)))
             (is (equal (getf diagnostics :effective-config)
                        (getf report :effective-config)))
             (is (equal (getf diagnostics :bootstrap-health)
                        (getf report :bootstrap-health)))
             (let* ((tree (getf dump :plugin-tree))
                    (rows (getf tree :rows)))
               (is (not (null (getf tree :rows))))
               (is (not (null (getf tree :active-row-ids))))
               (is (some (lambda (row)
                           (eq :core/model-gateway (getf row :plugin)))
                         rows))
               (is (equal tree (getf (getf dump :effective-config)
                                     :plugin-tree))))
             (let* ((composition (getf diagnostics :plugin-composition))
                    (plugins (getf composition :plugins))
                    (providers (getf composition :service-providers))
                    (session-plugin
                      (find :core/session plugins
                            :key (lambda (plugin) (getf plugin :plugin-id))
                            :test #'eq))
                    (session-service
                      (find :session-persistence providers
                            :key (lambda (provider) (getf provider :service-id))
                            :test #'eq))
                    (host-runtime
                      (find :host/runtime providers
                            :key (lambda (provider) (getf provider :service-id))
                            :test #'eq)))
               (is (= +session-plugin-composition-schema-version+
                      (getf composition :schema-version)))
               (is (eq :recorded (getf composition :status)))
               (is (not (null session-plugin)))
               (is (stringp (getf session-plugin :version)))
               (is (find :session-persistence
                         (getf session-plugin :service-contracts)
                         :key (lambda (contract) (getf contract :service-id))
                         :test #'eq))
               (is (not (null session-service)))
               (is (eq :core/session (getf session-service :plugin-id)))
               (is (string= "1.0" (getf session-service :contract-version)))
               (is (eq t (getf session-service :protected-p)))
               (is (not (null host-runtime)))
               (is (string= "1.0" (getf host-runtime :contract-version)))
               (is (equal composition (getf dump :plugin-composition)))
               (is (equal composition
                          (getf (getf dump :effective-config)
                                :plugin-composition))))
             (is (getf dump :effective-config))
             (is (equal (getf diagnostics :plugin-tree)
                        (getf health :plugin-tree)))
             (is (equal (getf diagnostics :bootstrap-health)
                        (getf health :bootstrap-health)))))
      (ignore-errors (runtime-close (headless-profile-runtime profile)))
      (ignore-errors (ailh-boot:bootstrap-shutdown host)))))
