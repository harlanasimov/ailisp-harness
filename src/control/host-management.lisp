(in-package #:ailh-control)

(defun %control-plugin-issue (plugin)
  (let* ((status (getf plugin :status))
         (reasons (if (eq status :waiting)
                      (getf plugin :waiting-reasons)
                      (getf plugin :degraded-reasons)))
         (issue-kind (cond
                       ((eq status :waiting) :waiting-for-services)
                       ((eq status :degraded) :degraded-services)
                       (t :not-started)))
         (message
           (cond
             ((eq status :waiting)
              (format nil "Plugin ~S is waiting for required services/dependencies."
                      (getf plugin :id)))
             ((eq status :degraded)
              (format nil "Plugin ~S is degraded due to missing optional services."
                      (getf plugin :id)))
             (t
              (format nil "Plugin ~S is ~S." (getf plugin :id) status)))))
    (append (list :plugin-id (getf plugin :id)
                  :issue issue-kind
                  :status status
                  :message message)
            (when (and reasons (member status '(:waiting :degraded) :test #'eq))
              (list :reasons (copy-tree reasons))))))

(defun control-host-diagnostics (host &key kernel-id)
  "Return plugin/kernel/config diagnostics for CLI and control clients."
  (check-type host control-host)
  (%with-host-lock (host)
    (let* ((plane (control-host-plane host))
           (kernel (kernel-data plane kernel-id))
           (state (getf kernel :state))
           (plugins (getf kernel :plugins))
           (issues
             (loop for plugin in plugins
                   for status = (getf plugin :status)
                   when (and (eq state :running) (not (eq status :started)))
                     collect (%control-plugin-issue plugin)))
           (config (handler-case (kernel-config-data plane kernel-id)
                     (error (condition)
                       (list :error (princ-to-string condition))))))
      (list :kernel-id (getf kernel :id)
            :state state
            :plugins plugins
            :issues issues
            :config config))))
