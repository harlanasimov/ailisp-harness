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
        (compose-profile :profile-path nil
                         :composition :unknown
                         :base-directory directory))
      (signals management-health-error
        (runtime-health-report :not-a-runtime))
      (signals management-health-error
        (management-health-report :not-a-runtime))
      (signals management-health-error
        (runtime-reload-all :not-a-runtime))
      (unwind-protect
           (let* ((config (make-runtime-config
                           :id "r503-health"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)
                           :bundles '(:builtin-tools)
                           :disabled-bundles
                           '(:workspace-instructions :orchestration :mcp :lsp)))
                  (runtime (setf runtime
                                 (make-runtime :context (make-context)
                                               :config config
                                               :start-managers nil))))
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
                  (composition (compose-profile
                                :profile-path nil
                                :composition :headless
                                :base-directory directory))
                  (config (make-runtime-config
                           :id "r503-report"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)
                           :bundles '(:builtin-tools)
                           :disabled-bundles
                           '(:workspace-instructions :orchestration :mcp :lsp)))
                  (runtime (setf runtime
                                 (make-runtime :context (make-context)
                                               :config config
                                               :start-managers nil)))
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
