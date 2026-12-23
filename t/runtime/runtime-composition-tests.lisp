(in-package #:ailh-tests)

(in-suite :ailh-runtime)

;;; R5-02 runtime composition root extraction

(defun r502-runtime-config (workspace directory &key (id "r502-runtime"))
  (runtime-config-from-profile-plist
   (list :id id
         :workspace-root (namestring workspace)
         :workspace-directory (namestring directory)
         :bundles '(:builtin-tools :workspace-instructions :orchestration)
         :disabled-bundles '(:mcp :lsp))
   :base-directory directory
   :id id))

(test r502-runtime-composition-capabilities-and-reports
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((config (r502-runtime-config workspace workspace))
                  (registry (make-runtime-capability-registry))
                  (context (make-context)))
             (runtime-capability-register registry :r502-provider
                                          :value :ready
                                          :owner :r502)
             (setf runtime (make-runtime :context context
                                         :config config
                                         :start-managers nil
                                         :capability-registry registry))
             (let ((effective (runtime-effective-config runtime))
                   (diagnostics (runtime-diagnostics runtime))
                   (bundle-report (runtime-bundle-report runtime))
                   (capability-ids (runtime-capability-ids registry)))
               (is (eq runtime (context-runtime context)))
               (is (eq registry (runtime-capability-registry-of runtime)))
               (is (eq (runtime-tool-registry runtime)
                       (context-runtime-tool-registry context)))
               (is (eq (runtime-tool-executor runtime)
                       (context-runtime-tool-executor context)))
               (is (member :prompt-registry capability-ids))
               (is (member :content-store capability-ids))
               (is (member :tool-registry capability-ids))
               (is (member :r502-provider capability-ids))
               (is (eq :ready
                       (runtime-capability-resolve registry :r502-provider)))
               (is (string= "r502-runtime" (getf effective :id)))
               (is (not (getf effective :closed-p)))
               (is (member :r502-provider (getf effective :capabilities)))
               (is (getf effective :registered-tools))
               (is (getf diagnostics :ok))
               (is (not (getf diagnostics :closed-p)))
               (is (null (getf diagnostics :issues)))
               (is (string= (namestring (truename workspace))
                            (getf diagnostics :workspace-root)))
               (is (member :builtin-tools (getf bundle-report :enabled)))
               (is (member :orchestration (getf bundle-report :enabled)))
               (is (runtime-closed-p (runtime-close runtime)))
               (is (runtime-closed-p (runtime-close runtime)))
               (is (getf (runtime-diagnostics runtime) :closed-p))
               (is (getf (runtime-effective-config runtime) :closed-p))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test r502-runtime-capability-plugin-registration
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((config (r502-runtime-config workspace workspace
                                               :id "r502-plugin"))
                  (context (make-context))
                  (plugin (make-runtime-capability-plugin
                           :id :r502-capability-plugin
                           :name "R5-02 capability plugin"
                           :capability-id :r502-plugin-capability
                           :factory (lambda (plugin-context)
                                      (declare (ignore plugin-context))
                                      :plugin-ready))))
             (setf runtime (make-runtime :context context
                                         :config config
                                         :start-managers nil))
             (let ((registry (context-runtime-capability-registry context)))
               (is (not (null registry)))
               (is (eq plugin (plugin-start plugin context)))
               (is (not (null (runtime-capability-find
                               registry :r502-plugin-capability))))
               (is (eq :plugin-ready
                       (runtime-capability-resolve
                        registry :r502-plugin-capability)))
               (is (eq :healthy (plugin-health plugin context)))
               (is (eq plugin (plugin-stop plugin context)))
               (is (null (runtime-capability-find
                          registry :r502-plugin-capability)))
               (signals invalid-runtime-config
                 (runtime-capability-resolve registry :r502-plugin-capability)))
             (is (runtime-closed-p (runtime-close runtime))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test r502-runtime-config-normalization-and-schema
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (artifact-dir (merge-pathnames "artifacts/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist artifact-dir)
      (let* ((config (runtime-config-from-profile-plist
                      (list :id "r502-config"
                            :workspace-root (namestring workspace)
                            :workspace-directory (namestring workspace)
                            :sandbox-mode :read-only
                            :approval-policy :never
                            :context (list :context-window 4096
                                           :artifact-directory
                                           (namestring artifact-dir)))
                      :base-directory directory
                      :id "r502-config"))
             (effective (runtime-config-effective-plist config))
             (schema (runtime-config-schema)))
        (is (string= "r502-config" (runtime-config-id config)))
        (is (eq :read-only (runtime-config-sandbox-mode config)))
        (is (eq :never (runtime-config-approval-policy config)))
        (is (= 4096 (getf (getf effective :context) :context-window)))
        (is (string= (namestring
                      (uiop:ensure-directory-pathname
                       (truename artifact-dir)))
                     (getf (getf effective :context) :artifact-directory)))
        (is (getf schema :top-level))
        (is (getf schema :context)))
      (signals invalid-runtime-config
        (runtime-config-from-profile-plist
         (list :workspace-root (namestring workspace)
               :context (list :context-window 0))
         :base-directory directory)))))

(test r505-runtime-schema-defaults-and-profile-error-attribution
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (registry (default-config-schema-registry)))
      (ensure-directories-exist workspace)
      (let ((config (make-runtime-config
                     :id "r505"
                     :workspace-root (namestring workspace)
                     :workspace-directory (namestring workspace))))
        (is (= (config-default-value registry :runtime-context :context-window)
               (runtime-config-context-window config)))
        (is (eq (config-default-value registry :runtime :sandbox-mode)
                (runtime-config-sandbox-mode config)))
        (is (equal (config-default-value registry :runtime :bundles)
                   (runtime-config-bundles config)))
        (is (= (config-default-value registry :attachment :attachment-max-files)
               (ailh-runtime:runtime-config-attachment-max-files config))))
      (handler-case
          (progn
            (runtime-config-from-profile-plist
             (list :workspace-root (namestring workspace)
                   :context '(:context-window 0))
             :base-directory directory
             :source "profile.sexp")
            (is nil "Expected invalid context value to fail."))
        (invalid-runtime-config (condition)
          (is (eq :runtime-context
                  (ailh-runtime:invalid-runtime-config-layer condition)))
          (is (eq :context-window
                  (ailh-runtime:invalid-runtime-config-key condition)))
          (is (search ":CONTEXT-WINDOW" (ailh-runtime:runtime-error-reason condition)))
          (is (search "layer :RUNTIME-CONTEXT" (ailh-runtime:runtime-error-reason condition)))
          (is (search "source profile.sexp" (ailh-runtime:runtime-error-reason condition)))
          (is (string= "profile.sexp"
                       (ailh-runtime:invalid-runtime-config-source condition)))))
      (handler-case
          (progn
            (runtime-config-from-profile-plist
             (list :workspace-root (namestring workspace) :unknown 1)
             :base-directory directory
             :source "profile.sexp")
            (is nil "Expected unknown profile key to fail."))
        (invalid-runtime-config (condition)
          (is (eq :profile (ailh-runtime:invalid-runtime-config-layer condition)))
          (is (eq :unknown (ailh-runtime:invalid-runtime-config-key condition)))
          (is (string= "profile.sexp"
                       (ailh-runtime:invalid-runtime-config-source condition)))
          (is (search "layer :PROFILE" (ailh-runtime:runtime-error-reason condition)))
          (is (search "source profile.sexp" (ailh-runtime:runtime-error-reason condition))))))))
