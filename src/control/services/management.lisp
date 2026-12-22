(in-package #:lisp-harness.control)

(defun control-host-diagnostics (host &key kernel-id)
  "Return plugin/kernel/config diagnostics for CLI and control clients."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let* ((plane (control-host-plane host))
           (kernel (kernel-data plane kernel-id))
           (state (getf kernel :state))
           (plugins (getf kernel :plugins))
           (issues
             (loop for plugin in plugins
                   for status = (getf plugin :status)
                   when (and (eq state :running) (not (eq status :started)))
                     collect (list :plugin-id (getf plugin :id)
                                   :issue :not-started
                                   :status status)))
           (config (handler-case (kernel-config-data plane kernel-id)
                     (error (condition)
                       (list :error (princ-to-string condition))))))
      (list :kernel-id (getf kernel :id)
            :state state
            :plugins plugins
            :issues issues
            :config config))))
