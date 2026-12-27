(in-package #:ailh-control)

(defun control-host-diagnostics-report (host &key kernel-id)
  "Return a structured diagnostics report: runtime, capabilities, health, and error codes."
  (check-type host control-host)
  (let* ((diagnostics (control-host-diagnostics host :kernel-id kernel-id))
         (config (getf diagnostics :config))
         (issues (getf diagnostics :issues))
         (config-error (and (listp config) (getf config :error))))
    (list :runtime (append (ailisp-harness-runtime-info)
                           (list :protocol-version +control-protocol-version+))
          :ok (and (null issues) (null config-error))
          :capabilities (control-host-capabilities host)
          :diagnostics diagnostics
          :health (getf diagnostics :health)
          :plugin-tree (copy-tree (getf diagnostics :plugin-tree))
          :plugin-composition (copy-tree (getf diagnostics :plugin-composition))
          :composition (copy-tree (getf diagnostics :composition))
          :lock-manifest (copy-tree (getf diagnostics :lock-manifest))
          :composition-plan (copy-tree (getf diagnostics :composition-plan))
          :service-providers (copy-tree (getf diagnostics :service-providers))
          :waiting-reasons (copy-tree (getf diagnostics :waiting-reasons))
          :effective-config (copy-tree (getf diagnostics :effective-config))
          :bootstrap-health (copy-tree (getf diagnostics :bootstrap-health))
          :bootstrap-diagnostics
          (copy-tree (getf diagnostics :bootstrap-diagnostics))
          :error-codes (control-error-code-reference))))

;;; Method dispatch and in-process bridge
