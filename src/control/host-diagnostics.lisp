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
          :error-codes (control-error-code-reference))))

;;; Method dispatch and in-process bridge
