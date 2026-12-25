(in-package #:ailh-tests)

(in-suite :ailh-services)

(test application-service-profile-facade-and-session-delegation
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
                   :id "m29-service"
                   :context context
                   :runtime runtime))
         (service (ailh-services:make-profile-application-service profile))
         (host (ailh-services:application-service-host service)))
    (is (typep service 'ailh-services:application-service))
    (is (typep host 'control-host))
    (is (eq profile (ailh-services:application-service-profile service)))
    (is (eq (headless-profile-runtime profile)
            (ailh-services:application-service-runtime service)))
    (let ((created (ailh-services:application-service-session-create
                    service :id "m29-session" :title "M29 Session")))
      (is (string= "m29-session" (getf created :id)))
      (let ((summaries (ailh-services:application-service-session-summaries
                        service :id "m29-session")))
        (is (= 1 (length summaries)))
        (is (string= "M29 Session" (getf (first summaries) :title)))))
    (let* ((event (ailh-services:application-service-emit
                   service :test.m29 nil))
           (batch (ailh-services:application-service-follow
                   service :after (1- (getf event :sequence)) :limit 8)))
      (is-true (some (lambda (item) (eq :test.m29 (getf item :type)))
                     (getf batch :events))))))

(test application-service-ensure-coerces-host-service-and-profile
  (let* ((host (make-control-host))
         (from-host (ailh-services:ensure-application-service host))
         (same (ailh-services:ensure-application-service from-host))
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
                   :id "m29-coerce"
                   :context context
                   :runtime runtime))
         (from-profile (ailh-services:ensure-application-service profile)))
    (is (eq same from-host))
    (is (eq host (ailh-services:application-service-host from-host)))
    (is (eq profile
            (ailh-services:application-service-profile from-profile)))))

(test protocols-accept-application-service-facade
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
                   :id "m29-protocol"
                   :context context
                   :runtime runtime))
         (service (ailh-services:make-profile-application-service profile))
         (adapter (make-control-adapter :service service))
         (sdk (make-sdk-server :service service))
         (acp (make-acp-server :service service)))
    (is (eq service (control-adapter-service adapter)))
    (is (typep sdk 'sdk-server))
    (is (typep acp 'acp-server))
    (let ((capabilities (control-adapter-result adapter :capabilities)))
      (is (listp (getf capabilities :methods))))))

(test ap2-host-profile-services-and-mode-resolution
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
                   :id "ap2-host-services"
                   :auth-token "host-service-token"
                   :context context
                   :runtime runtime))
         (host (headless-profile-bootstrap-host profile))
         (service (ailh-services:make-profile-application-service profile))
         (control-host (ailh-services:application-service-host service)))
    (unwind-protect
         (progn
           (is (equal (list :host/control-plane :host/session-backend
                            :host/runtime :host/control-host-factory)
                      (ailh-boot:bootstrap-host-service-ids host)))
           (is (eq (headless-profile-runtime profile)
                   (application-service-resolve-host-service
                    service :host/runtime)))
           (is (eq (headless-profile-session-backend profile)
                   (application-service-resolve-host-service
                    service :host/session-backend)))
           (is (eq (headless-profile-plane profile)
                   (application-service-resolve-host-service
                    service :host/control-plane)))
           (is (typep control-host 'control-host))
           (is (string= "host-service-token"
                        (ailh-services:application-service-auth-token service)))
           (is (eq (headless-profile-context profile)
                   (ailh-control:control-host-context control-host)))
           (let ((override (ailh-services:make-profile-application-service
                            profile :auth-token "override-token")))
             (is (string= "override-token"
                          (ailh-services:application-service-auth-token
                           override))))
           (let ((observed '()))
             (dolist (mode '(:headless :tui :serve :control :socket :acp :sdk))
               (let ((result
                       (ailh-services:application-service-launch-mode
                        service mode
                        :launcher
                        (lambda (boot-host arguments)
                          (declare (ignore arguments))
                          (setf observed
                                (list mode
                                      (eq boot-host host)
                                      (ailh-services:application-service-mode-services
                                       service)))
                          mode))))
                 (is (eq mode result))
                 (is (eq mode (nth 0 observed)))
                 (is (nth 1 observed))
                 (let ((resolved (nth 2 observed)))
                   (is (eq (headless-profile-runtime profile)
                           (getf resolved :host/runtime)))
                   (is (eq (headless-profile-session-backend profile)
                           (getf resolved :host/session-backend)))
                   (when (member mode '(:serve :control :socket :acp :sdk))
                     (is (eq (headless-profile-plane profile)
                             (getf resolved :host/control-plane)))
                     (is (functionp
                          (getf resolved :host/control-host-factory))))))
               (is (eq mode (ailh-boot:bootstrap-host-mode host))))
             (is (equal '(:headless :tui :serve :control :socket :acp :sdk)
                        (ailh-boot:bootstrap-host-mode-history host))))
           (let ((resolved
                   (ailh-services:application-service-launch-mode
                    service :headless
                    :services '(:host/session-backend)
                    :launcher (lambda (boot-host arguments)
                                (declare (ignore boot-host arguments))
                                (ailh-services:application-service-mode-services
                                 service)))))
             (is (equal (list :host/session-backend
                              (headless-profile-session-backend profile))
                        resolved)))
           (is (equal '(:host/runtime "1.0" :host/session-backend "1.0")
                      (application-mode-required-services :headless)))
           (is (member :host/control-host-factory
                       (application-mode-required-services :acp)))
           (handler-case
               (progn
                 (ailh-services:application-service-launch-mode
                  service :headless
                  :services '(:host/missing)
                  :launcher (lambda (boot-host arguments)
                              (declare (ignore boot-host arguments))
                              :unused))
                 (fail "Expected missing host service error."))
             (ailh-boot:bootstrap-service-error (condition)
               (is (eq :host/missing
                       (ailh-boot:bootstrap-service-error-service-id condition)))
               (is (eq :headless
                       (ailh-boot:bootstrap-service-error-mode condition))))))
      (ignore-errors (runtime-close (headless-profile-runtime profile)))
      (ailh-boot:bootstrap-shutdown host))))

(test ap2-close-service-hosts-shuts-down-owned-hosts
  (let* ((host (ailh-boot:make-bootstrap-host))
         (other (ailh-boot:make-bootstrap-host)))
    (ailh-boot:bootstrap-register-service host :host/owned :value :value)
    (ailh-boot:bootstrap-start host)
    (is (eq :started (ailh-boot:bootstrap-host-state host)))
    (close-service-hosts (list host other))
    (is (ailh-boot:bootstrap-shutdown-p host))
    (is (ailh-boot:bootstrap-shutdown-p other))
    (is (null (ailh-boot:bootstrap-host-service-ids host)))))

(test ap2-bootstrap-diagnostics-health-doctor-and-config-dump
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile-file (merge-pathnames "diagnostics.sexp" directory)))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile-file
       (format nil "(:id \"diag-profile\" :workspace-root ~S :workspace-directory ~S)~%"
               (namestring workspace) (namestring workspace)))
      (let ((loaded (load-headless-profile profile-file)))
        (unwind-protect
             (let* ((kernel (headless-profile-kernel loaded))
                    (service (ailh-services:make-profile-application-service loaded))
                    (initial-dump
                      (ailh-services:application-service-dump-config-data service)))
               (is (getf initial-dump :diagnostics))
               (is (getf (getf initial-dump :diagnostics) :ok))
               (kernel-register-plugin
                kernel
                (make-recording-plugin
                 :diag/missing
                 :required-service-injections
                 '((:id :diag/missing-service :contract-version "1.0"))))
               (let* ((health (ailh-services:application-service-health-report service))
                      (health-text
                        (ailh-services:service-format-health-report health))
                      (doctor (ailh-services:application-service-plugin-doctor service))
                      (doctor-text
                        (ailh-services:service-format-plugin-report doctor))
                      (dump
                        (ailh-services:application-service-dump-config-data service))
                      (diagnostics (getf dump :diagnostics)))
                 (is (not (getf health :ok)))
                 (is (eq :degraded (getf health :status)))
                 (is (getf health :bootstrap))
                 (is (eq :bootstrap/missing-service
                         (getf (getf health :bootstrap) :code)))
                 (is (some (lambda (issue)
                             (and (eq :bootstrap (getf issue :kind))
                                  (eq :bootstrap/missing-service
                                      (getf issue :code))))
                           (getf health :issues)))
                 (is (search "Bootstrap diagnostics: failed" health-text))
                 (is (search "bootstrap/missing-service" health-text))
                 (is (not (getf doctor :ok)))
                 (is (some (lambda (issue)
                             (eq :bootstrap/missing-service
                                 (getf issue :code)))
                           (getf doctor :issues)))
                 (is (getf doctor :bootstrap-diagnostics))
                 (is (search "bootstrap/missing-service" doctor-text))
                 (is (eq :bootstrap/missing-service
                         (getf diagnostics :code)))
                 (is (some (lambda (issue)
                             (and (eq :bootstrap/missing-service
                                      (getf issue :code))
                                  (eq :diag/missing
                                      (getf issue :plugin-id))))
                           (getf diagnostics :issues)))))
          (ignore-errors
           (runtime-close (headless-profile-runtime loaded)))
          (ignore-errors
           (ailh-boot:bootstrap-shutdown
            (headless-profile-bootstrap-host loaded))))))))
