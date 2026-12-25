(in-package #:ailh-tests)

(in-suite :ailh-hello-plugin)

(test hello-plugin-defaults-and-config-validation
  (let ((plugin (make-hello-plugin)))
    (is (typep plugin 'hello-plugin))
    (is (eq :hello (plugin-id plugin)))
    (is (string= "Hello Plugin" (plugin-name plugin)))
    (is (string= "1.0.0" (plugin-version plugin)))
    (is (equal '(:greeting "Hello"
                 :recipient "AILisp Harness"
                 :punctuation "!")
               (plugin-config plugin)))
    (is (string= "Hello, AILisp Harness!" (hello-plugin-greeting plugin)))
    (is (string= "Hello, AILisp Harness!" (format-greeting "Hello" "AILisp Harness")))
    (is (string= "Hello!" (format-greeting "Hello" "")))
    (signals invalid-plugin-config-value
      (make-hello-plugin :greeting 42))))

(test hello-plugin-lifecycle-publishes-service-contribution-and-listener
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (make-hello-plugin :greeting "Hi"
                                    :recipient "Ada"
                                    :punctuation "?")))
    (kernel-register-plugin kernel plugin)
    (is (eq :registered (plugin-status plugin)))
    (is (eq :degraded (plugin-health plugin context)))
    (kernel-start kernel)
    (is (kernel-running-p kernel))
    (is (eq :started (plugin-status plugin)))
    (let ((service (context-resolve-service context :hello/greeting)))
      (is (typep service 'greeting-service))
      (is (string= "Hi, Ada?" (greeting-message service)))
      (is (string= "Hi, Grace?" (greeting-message service "Grace"))))
    (let* ((registry (kernel-service-registry kernel))
           (definition (service-registry-find registry +greeting-service-id+))
           (service (context-resolve-service context :hello/greeting)))
      (is (not (null definition)))
      (is (string= +greeting-service-contract-version+
                   (service-definition-contract-version definition)))
      (is (eq service (service-registry-resolve registry +greeting-service-id+))))
    (multiple-value-bind (contribution found-p)
        (scope-find (kernel-plugin-scope kernel :hello) :hello :greeting)
      (is (not (null found-p)))
      (is (eq contribution (context-resolve-service context :hello/greeting))))
    (let ((event-context (kernel-dispatch-event
                          kernel +greet-event-type+
                          :data (list :recipient "Grace"))))
      (is (equal '("Hi, Grace?") (event-context-results event-context))))
    (let ((health (kernel-health-check kernel)))
      (is (getf health :ok))
      (is (eq :healthy
              (getf (first (getf health :plugins)) :health))))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-status plugin)))
    (is (eq :degraded (plugin-health plugin context)))
    (is (not (context-service-present-p context :hello/greeting)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     +greeting-service-id+)))
    (is (null (kernel-plugin-scope kernel :hello)))
    (is (= 0 (event-registry-listener-count (kernel-event-registry kernel))))))

(test hello-plugin-stop-and-restart-rebuilds-runtime-state
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (make-hello-plugin :recipient "Restart")))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (let ((first-service (context-resolve-service context :hello/greeting)))
      (kernel-stop-plugin kernel :hello)
      (is (eq :stopped (plugin-status plugin)))
      (is (not (context-service-present-p context :hello/greeting)))
      (kernel-start-plugin kernel :hello)
      (is (eq :started (plugin-status plugin)))
      (let ((second-service (context-resolve-service context :hello/greeting)))
        (is (typep second-service 'greeting-service))
        (is (not (eq first-service second-service)))
        (is (string= "Hello, Restart!" (greeting-message second-service)))))
    (kernel-stop kernel)
    (is (not (context-service-present-p context :hello/greeting)))))

;;; Hello extension plugin through bundle/profile composition

(test hello-plugin-loads-through-bootstrap-host-plugin-tree
  (let* ((root (asdf:system-source-directory "ailh"))
         (plugin-dir (merge-pathnames "examples/plugins/" root))
         (catalog (make-plugin-catalog
                   :descriptors (discover-plugin-descriptors plugin-dir)))
         (tree (list :schema-version 1
                     :plugin-bundles '()
                     :disabled-plugin-bundles '()
                     :trusted-plugins '()
                     :rows
                     (list (list :id :hello-row
                                 :plugin :hello
                                 :config '(:greeting "Hi"
                                           :recipient "Ada"
                                           :punctuation "?")
                                 :disabled nil
                                 :replace nil
                                 :active-p t
                                 :bundles '()
                                 :sources '()
                                 :service-binding
                                 (list :service :hello/greeting
                                       :contract-version "1.0"
                                       :required t)))
                     :issues nil))
         (context (make-context))
         (host (ailh-boot:make-bootstrap-host
                :context context
                :catalog catalog
                :profile-plugin-tree tree)))
    (unwind-protect
         (progn
           (ailh-boot:bootstrap-activate-plugin-tree host :start t)
           (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                  (service
                    (service-registry-resolve
                     (ailh-kernel:kernel-service-registry kernel)
                     +greeting-service-id+)))
             (is (typep service 'greeting-service))
             (is (string= "Hi, Ada?" (greeting-message service)))
             (is (eq service (context-resolve-service context :hello/greeting)))
             (is (equal '("Hi, Grace?")
                        (event-context-results
                         (kernel-dispatch-event
                          kernel +greet-event-type+
                          :data (list :recipient "Grace")))))
             (let ((report (ailh-boot:bootstrap-host-diagnostics
                            host :stage :inspect)))
               (is (getf report :ok))
               (is (null (getf report :warnings)))))
           ;; Disabling the row removes it from active plugin rows.
           (let* ((disabled-tree
                    (list :schema-version 1
                          :plugin-bundles '()
                          :disabled-plugin-bundles '()
                          :trusted-plugins '()
                          :rows
                          (list (list :id :hello-row
                                      :plugin :hello
                                      :config nil
                                      :disabled t
                                      :replace nil
                                      :active-p nil
                                      :bundles '()
                                      :sources '()))
                          :issues nil))
                  (disabled-host
                    (ailh-boot:make-bootstrap-host
                     :catalog catalog
                     :profile-plugin-tree disabled-tree)))
             (unwind-protect
                  (let ((report
                          (ailh-boot:bootstrap-host-diagnostics
                           disabled-host :stage :inspect)))
                    (is (getf report :ok))
                    (is (null (kernel-find-plugin
                               (ailh-boot:bootstrap-host-kernel disabled-host)
                               :hello))))
               (ailh-boot:bootstrap-shutdown disabled-host))))
      (ailh-boot:bootstrap-shutdown host))))

(test hello-plugin-profile-row-discovers-installed-store-manifest
  (m24-with-temp-dir (directory)
    (let* ((root (asdf:system-source-directory "ailh"))
           (source (merge-pathnames "examples/plugins/hello/" root))
           (home (merge-pathnames "home/" directory))
           (xdg-data (merge-pathnames "data/" directory))
           (xdg-config (merge-pathnames "config/" directory))
           (xdg-state (merge-pathnames "state/" directory))
           (xdg-cache (merge-pathnames "cache/" directory))
           (workspace (merge-pathnames "workspace/" directory))
           (plugin-target (merge-pathnames "ailisp-harness/plugins/hello/"
                                           xdg-data))
           (profile (merge-pathnames "hello-profile.sexp" directory))
           (adapter
             (make-fake-runtime-adapter
              :environment
              (list (cons "HOME" (namestring home))
                    (cons "XDG_DATA_HOME" (namestring xdg-data))
                    (cons "XDG_CONFIG_HOME" (namestring xdg-config))
                    (cons "XDG_STATE_HOME" (namestring xdg-state))
                    (cons "XDG_CACHE_HOME" (namestring xdg-cache)))))
           (loaded nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist plugin-target)
      (dolist (name '("plugin.sexp" "hello.lisp" "package.lisp"))
        (uiop:copy-file (merge-pathnames name source)
                        (merge-pathnames name plugin-target)))
      (m24-write-file
       profile
       (format nil "(:id \"hello-profile\" :workspace-root ~S :workspace-directory ~S :session-directory nil :plugin-bundles (:core-base) :start-plugins t :plugins ((:id :hello-row :plugin :hello :config (:greeting \"Hello\" :recipient \"Tree\" :punctuation \"?\") :service-binding :hello/greeting)))~%"
               (namestring workspace) (namestring workspace)))
      (with-runtime-adapter (adapter)
        (unwind-protect
             (progn
               (setf loaded (load-headless-profile profile))
               (let* ((host (headless-profile-bootstrap-host loaded))
                      (kernel (headless-profile-kernel loaded))
                      (context (headless-profile-context loaded))
                      (service
                        (service-registry-resolve
                         (ailh-kernel:kernel-service-registry kernel)
                         +greeting-service-id+)))
                 (is (eq :started (plugin-status
                                   (kernel-find-plugin kernel :hello))))
                 (is (string= "Hello, Tree?" (greeting-message service)))
                 (is (eq service (context-resolve-service context :hello/greeting)))
                 (is (null (getf (ailh-boot:bootstrap-host-diagnostics
                                  host :stage :inspect) :warnings)))))
          (when loaded
            (ignore-errors
              (runtime-close (headless-profile-runtime loaded)))
            (ignore-errors
              (ailh-boot:bootstrap-shutdown
               (headless-profile-bootstrap-host loaded)))))))))
