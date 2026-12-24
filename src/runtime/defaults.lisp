(in-package #:ailh-runtime)

;;; Default runtime component construction when no kernel service is supplied

(defun %runtime-default-prompt-registry (context)
  (declare (ignore context))
  (make-prompt-section-registry))

(defun %runtime-default-content-store (context)
  (let ((config (getf context :config)))
    (if (runtime-config-artifact-directory config)
        (make-file-content-store
         :directory (runtime-config-artifact-directory config))
        (make-memory-content-store))))

(defun %runtime-default-attachment-store (context)
  (let ((config (getf context :config)))
    (make-attachment-store
     :directory (runtime-config-attachment-directory config)
     :max-files (runtime-config-attachment-max-files config)
     :max-image-bytes (runtime-config-attachment-max-image-bytes config)
     :max-file-bytes (runtime-config-attachment-max-file-bytes config)
     :max-total-bytes (runtime-config-attachment-max-total-bytes config))))

(defun %runtime-default-security-manager (context)
  (or (getf context :security-manager)
      (default-security-manager)))

(defun %runtime-default-execution-service (context)
  (getf context :execution-service))

(defun %runtime-default-execution (context)
  (let ((config (getf context :config)))
    (or (getf context :execution)
        (make-advanced-execution
         :workspace-root (runtime-config-workspace-root config)
         :workspace-directory (runtime-config-workspace-directory config)
         :terminal-config (runtime-config-terminal config)
         :run-code-config (runtime-config-run-code config)
         :worktree-config (runtime-config-worktrees config)
         :browser-adapter (getf context :browser-adapter)
         :computer-use-adapter (getf context :computer-use-adapter)
         :execution-service (getf context :execution-service)
         :security-manager (getf context :security-manager)))))

(defun %runtime-default-tool-registry (context)
  (declare (ignore context))
  (make-tool-registry))

(defun %runtime-default-tool-executor (context)
  (let ((config (getf context :config)))
    (make-tool-executor
     :approval-hook (getf context :approval-hook)
     :question-hook (getf context :question-hook)
     :approval-policy (runtime-config-approval-policy config)
     :security-manager (getf context :security-manager)
     :execution-service (getf context :execution-service)
     :sandbox-policy
     (make-sandbox-policy
      :mode (runtime-config-sandbox-mode config)
      :workspace-roots (list (runtime-config-workspace-root config))
      :additional-roots (runtime-config-additional-roots config)
      :allow-network-p (runtime-config-allow-network-p config)))))

(defun %runtime-default-model-gateway (context)
  (make-model-gateway :name "runtime-model-gateway"
                      :context (getf context :context)))

(defun %runtime-default-agent-manager (context)
  (let* ((config (getf context :config))
         (app-context (getf context :context))
         (existing (and (typep app-context 'context)
                        (context-get app-context +agent-manager-context-key+ nil)))
         (registry (and (typep app-context 'context)
                        (context-get app-context +agent-registry-context-key+ nil)))
         (loop (and (typep app-context 'context)
                    (context-get app-context +agent-loop-context-key+ nil))))
    (or (and (typep existing 'agent-manager) existing)
        (make-agent-manager
         :registry (and (typep registry 'agent-registry) registry)
         :agent-loop (and (typep loop 'agent-loop) loop)
         :runtime-id (or (getf context :runtime-id)
                         (runtime-config-id config))
         :persistence-service (getf context :persistence-service)))))
