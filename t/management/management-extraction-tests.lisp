(in-package #:ailh-tests)

(in-suite :ailh-management)

;;; R5-03 management plane extraction

(test r503-management-profile-and-health-errors
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil))
      (ensure-directories-exist workspace)
      (signals invalid-management-profile
        (validate-profile-plist '(:unknown 1)))
      (signals invalid-management-profile
        (ailh-services:load-profile (list :id "unknown-composition")
                                    :composition :unknown
                                    :base-directory directory))
      (signals management-health-error
        (runtime-health-report :not-a-runtime))
      (signals management-health-error
        (management-health-report :not-a-runtime))
      (signals management-health-error
        (runtime-reload-all :not-a-runtime))
      (unwind-protect
           (let* ((context (make-context))
                  (config (make-runtime-config
                           :id "r503-health"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)))
                  (runtime (setf runtime
                                 (make-runtime
                                  :context context
                                  :config config
                                  :service-registry
                                  (make-test-runtime-services
                                   context config
                                   :services '(:builtin-tools)
                                   :start-managers nil)))))
             (is (getf (runtime-health-report runtime) :ok))
             (runtime-close runtime)
             (let ((report (runtime-health-report runtime)))
               (is (not (getf report :ok)))
               (is (eq :degraded (getf report :status)))
               (is (getf report :closed-p))
               (is (some (lambda (issue)
                           (eq :closed (getf issue :issue)))
                         (getf report :issues)))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test r503-management-health-report-and-plugin-store-errors
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (store-directory (merge-pathnames "plugins/" directory))
           (runtime nil))
      (ensure-directories-exist workspace)
      (signals invalid-plugin-store
        (make-plugin-store :directory 42))
      (signals plugin-store-error
        (plugin-install (make-plugin-store :directory store-directory)
                        (merge-pathnames "missing-plugin/" directory)))
      (unwind-protect
           (let* ((store (make-plugin-store :directory store-directory))
                  (context (make-context))
                  (composition (compose-profile
                                :profile-path nil
                                :composition :headless
                                :base-directory directory))
                  (config (make-runtime-config
                           :id "r503-report"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)))
                  (runtime (setf runtime
                                 (make-runtime
                                  :context context
                                  :config config
                                  :service-registry
                                  (make-test-runtime-services
                                   context config
                                   :services '(:builtin-tools)
                                   :start-managers nil))))
                  (report (management-health-report
                           runtime :plugin-store store :composition composition))
                  (text (format-health-report report)))
             (is (getf report :ok))
             (is (eq :healthy (getf report :status)))
             (is (getf (getf report :runtime) :ok))
             (is (getf (getf report :plugins) :ok))
             (is (eq :headless
                     (getf (getf report :composition) :composition)))
             (is (search "Health: ok" text))
             (is (search "Plugin store:" text))
             (is (search "Profile composition:" text)))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test r505-profile-layers-use-shared-resolution-and-attribute-errors
  (m24-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "profile.sexp" directory))
           (patch (merge-pathnames "patch.sexp" directory))
           (bad-patch (merge-pathnames "bad-patch.sexp" directory))
           (unsafe (merge-pathnames "unsafe.sexp" directory)))
      (m24-write-file profile "(:id \"r505\" :version \"1.0.0\" :configuration (:time-context (:enabled t :timezones (:utc))) :plugins ((:id :core/builtin-tools :plugin :core/builtin-tools :config (:web-config (:max-redirects 2)))))")
      (m24-write-file patch "(:configuration (:time-context (:market-session-p nil)) :plugins ((:id :core/builtin-tools :plugin :core/builtin-tools :config (:web-config (:max-bytes 20000)))))")
      (let* ((composition (compose-profile :profile-path profile
                                           :patches (list patch)
                                           :base-directory directory))
             (effective (profile-composition-effective composition))
             (layers (profile-composition-layers composition)))
        (is (eq t (getf (getf effective :time-context) :enabled)))
        (is (eq nil (getf (getf effective :time-context) :market-session-p)))
        (let* ((tree (profile-composition-plugin-tree composition))
               (builtin-row (ailh-boot:bootstrap-plugin-tree-find-row
                             tree :core/builtin-tools)))
          (is (= 2 (getf (getf (getf builtin-row :config) :web-config)
                         :max-redirects)))
          (is (= 20000 (getf (getf (getf builtin-row :config) :web-config)
                             :max-bytes))))
        (is (every (lambda (layer) (typep layer 'ailh-config:config-layer))
                   layers)))
      (m24-write-file bad-patch "(:configuration (:max-turns 0))")
      (handler-case
          (progn
            (ailh-services:load-profile profile :patches (list bad-patch)
                                        :base-directory directory)
            (is nil "Expected invalid patch value to fail."))
        (invalid-management-profile (condition)
          (is (eq :patch (ailh-services:invalid-management-profile-layer condition)))
          (is (eq :max-turns (ailh-services:invalid-management-profile-key condition)))
          (is (string= (namestring (truename bad-patch))
                       (ailh-services:invalid-management-profile-source condition)))
          (is (search "layer :PATCH" (ailh-services:management-error-reason condition)))
          (is (search "key :MAX-TURNS" (ailh-services:management-error-reason condition)))
          (is (search (namestring (truename bad-patch))
                      (ailh-services:management-error-reason condition)))))
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (handler-case
          (progn
            (ailh-services:load-profile unsafe :base-directory directory)
            (is nil "Expected unsafe profile reader to fail."))
        (invalid-management-profile (condition)
          (is (eq :profile
                  (ailh-services:invalid-management-profile-layer condition)))
          (is (string= (namestring (truename unsafe))
                       (ailh-services:invalid-management-profile-source condition))))))))

(test r503-default-plugin-directory-uses-xdg-data-home
  (let ((adapter (ailh-platform:make-fake-runtime-adapter
                  :environment '(("HOME" . "/home/xdg-plugin")
                                 ("XDG_DATA_HOME" . "/tmp/xdg-plugin-data")))))
    (ailh-platform:with-runtime-adapter (adapter)
      (is (string= "/tmp/xdg-plugin-data/ailisp-harness/plugins"
                   (string-right-trim
                    "/"
                    (namestring (ailh-management:default-plugin-directory)))))))
  (let ((adapter (ailh-platform:make-fake-runtime-adapter
                  :environment '(("HOME" . "/home/xdg-plugin")))))
    (ailh-platform:with-runtime-adapter (adapter)
      (is (string= "/home/xdg-plugin/.ailisp-harness/plugins"
                   (string-right-trim
                    "/"
                    (namestring (ailh-management:default-plugin-directory))))))))

(test r503-default-profile-path-uses-xdg-config-home
  (let ((adapter (ailh-platform:make-fake-runtime-adapter
                  :environment '(("HOME" . "/home/xdg-profile")
                                 ("XDG_CONFIG_HOME" . "/tmp/xdg-profile-config")))))
    (ailh-platform:with-runtime-adapter (adapter)
      (is (string= "/tmp/xdg-profile-config/ailisp-harness/profile.sexp"
                   (namestring (ailh-services:default-profile-path))))))
  (let ((adapter (ailh-platform:make-fake-runtime-adapter
                  :environment '(("HOME" . "/home/xdg-profile")))))
    (ailh-platform:with-runtime-adapter (adapter)
      (is (string= "/home/xdg-profile/.ailisp-harness/profile.sexp"
                   (namestring (ailh-services:default-profile-path)))))))

(test r503-default-user-paths-prefer-home-directory-and-support-xdg
  (session-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (legacy (merge-pathnames ".ailisp-harness/" home))
           (xdg-config (merge-pathnames "xdg-config/" directory))
           (xdg-fallback-plugins
             (merge-pathnames ".local/share/ailisp-harness/plugins/" home)))
      (ensure-directories-exist legacy)
      (ensure-directories-exist xdg-fallback-plugins)
      (let ((adapter (ailh-platform:make-fake-runtime-adapter
                      :environment
                      (list (cons "HOME" (namestring home))))))
        (ailh-platform:with-runtime-adapter (adapter)
          (is (string= (namestring (merge-pathnames "profile.sexp" legacy))
                       (namestring (ailh-services:default-profile-path))))
          (is (string= (string-right-trim
                        "/"
                        (namestring (merge-pathnames "plugins/" legacy)))
                       (string-right-trim
                        "/"
                        (namestring (ailh-management:default-plugin-directory)))))
          (is (equal (list (merge-pathnames "profile.sexp" legacy))
                     (ailh-services:default-profile-paths)))
          (is (equal (list (merge-pathnames "plugins/" legacy)
                           xdg-fallback-plugins)
                     (ailh-management:default-plugin-directories)))))
      (let ((adapter (ailh-platform:make-fake-runtime-adapter
                      :environment
                      (list (cons "HOME" (namestring home))
                            (cons "XDG_CONFIG_HOME" (namestring xdg-config))))))
        (ailh-platform:with-runtime-adapter (adapter)
          (is (string= (namestring (merge-pathnames
                                    "ailisp-harness/profile.sexp" xdg-config))
                       (namestring (ailh-services:default-profile-path))))
          (is (equal (list (merge-pathnames "profile.sexp" legacy))
                     (ailh-services:default-profile-paths)))
          (is (= 1 (length (ailh-services:default-profile-paths)))))))))

(test r503-profile-template-is-secret-free-and-valid
  (let* ((root (asdf:system-source-directory "ailh"))
         (template (merge-pathnames "examples/profiles/profile.sexp.example" root))
         (text (uiop:read-file-string template))
         (plist (read-safe-profile-file template))
         (config (getf plist :configuration)))
    (validate-profile-plist plist :allow-control-keys nil :source (namestring template))
    (is (string= "profile" (getf plist :id)))
    (is (string= "/path/to/workspace" (getf config :workspace-root)))
    (is (string= "/path/to/sessions/" (getf config :session-directory)))
    (is (search "/path/to/workspace" text))
    (is (search ":bundles" text))
    (is (search ":plugins" text))
    (is (search "DEEPSEEK_API_KEY" text))
    (is (not (search "sk-" text)))
    (let* ((composition (compose-profile :profile-path template :base-directory root))
           (effective (getf (profile-composition-dump composition) :effective)))
      (is (string= "profile" (getf effective :id)))
      (is (eq :profile (profile-composition-name composition))))))

(test r503-default-session-backend-uses-user-state-directory
  (session-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (legacy (merge-pathnames ".ailisp-harness/" home))
           (xdg-state (merge-pathnames "xdg-state/" directory))
           (profile-without-directory (merge-pathnames "profile-default.sexp" directory))
           (profile-memory (merge-pathnames "profile-memory.sexp" directory)))
      (flet ((trim (pathname)
               (string-right-trim "/" (namestring pathname))))
        (m24-write-file profile-without-directory (format nil "(:id \"default-session\")~%"))
        (m24-write-file profile-memory (format nil "(:id \"memory-session\" :configuration (:session-directory nil))~%"))
        (let ((adapter (ailh-platform:make-fake-runtime-adapter
                        :environment
                        (list (cons "HOME" (namestring home))))))
          (ailh-platform:with-runtime-adapter (adapter)
            (let ((backend (ailh-services:resolve-service-session-backend nil)))
              (is (typep backend 'ailh-session:file-session-backend))
              (is (string= (trim (merge-pathnames ".ailisp-harness/sessions/" home))
                           (trim (file-session-backend-directory backend)))))
            (let ((profile (ailh-services:load-headless-profile
                            profile-without-directory)))
              (is (typep (headless-profile-session-backend profile)
                         'ailh-session:file-session-backend))
              (is (string= (trim (merge-pathnames ".ailisp-harness/sessions/" home))
                           (trim (file-session-backend-directory
                                  (headless-profile-session-backend profile))))))
            (let ((profile (ailh-services:load-headless-profile profile-memory)))
              (is (typep (headless-profile-session-backend profile)
                         'ailh-session:memory-session-backend)))))
        (ensure-directories-exist legacy)
        (let ((adapter (ailh-platform:make-fake-runtime-adapter
                        :environment
                        (list (cons "HOME" (namestring home))))))
          (ailh-platform:with-runtime-adapter (adapter)
            (let ((backend (ailh-services:resolve-service-session-backend nil)))
              (is (typep backend 'ailh-session:file-session-backend))
              (is (string= (trim (merge-pathnames "sessions/" legacy))
                           (trim (file-session-backend-directory backend)))))))
        (let ((adapter (ailh-platform:make-fake-runtime-adapter
                        :environment
                        (list (cons "HOME" (namestring home))
                              (cons "XDG_STATE_HOME" (namestring xdg-state))))))
          (ailh-platform:with-runtime-adapter (adapter)
            (let ((backend (ailh-services:resolve-service-session-backend nil)))
              (is (typep backend 'ailh-session:file-session-backend))
              (is (string= (trim (merge-pathnames
                                  "ailisp-harness/sessions/" xdg-state))
                           (trim (file-session-backend-directory backend)))))))))))
