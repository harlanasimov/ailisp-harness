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

(defun %control-merge-diagnostic-issues (control-issues health-issues)
  (let ((issues (copy-list control-issues)))
    (dolist (health-issue health-issues)
      (let* ((key (list (getf health-issue :plugin-id)
                        (getf health-issue :issue)))
             (existing
               (find key issues
                     :key (lambda (issue)
                            (list (getf issue :plugin-id)
                                  (getf issue :issue)))
                     :test #'equal)))
        (if existing
            (setf issues
                  (substitute
                   (append (copy-list existing)
                           (list :health (getf health-issue :health)
                                 :waiting-reasons
                                 (copy-tree (getf health-issue
                                                  :waiting-reasons))
                                 :degraded-reasons
                                 (copy-tree (getf health-issue
                                                  :degraded-reasons))
                                 :service-providers
                                 (copy-tree (getf health-issue
                                                  :service-providers))))
                   existing issues :test #'eq))
            (setf issues (append issues (list (copy-tree health-issue)))))))
    issues))

(defun control-host-diagnostics (host &key kernel-id)
  "Return plugin, service, contribution, health, and config diagnostics.

The structured result includes :PLUGINS, :PLUGIN-STATES, :SERVICE-GRAPH,
:SCOPED-CONTRIBUTIONS, :HEALTH, actionable :ISSUES, and :CONFIG."
  (check-type host control-host)
  (%with-host-lock (host)
    (let* ((plane (control-host-plane host))
           (kernel (kernel-data plane kernel-id))
           (kernel-object (multiple-value-bind (object id)
                              (%lookup-control-entry plane :kernel kernel-id)
                            (declare (ignore id))
                            object))
           (state (getf kernel :state))
           (plugins (getf kernel :plugins))
           (health (handler-case
                       (kernel-health-check kernel-object)
                     (error (condition)
                       (list :ok nil
                             :waiting-plugins '()
                             :degraded-plugins '()
                             :issues
                             (list (list :plugin-id nil
                                         :issue :health-check-error
                                         :message (princ-to-string condition)))
                             :plugins '()))))
           (control-issues
             (loop for plugin in plugins
                   for status = (getf plugin :status)
                   when (and (eq state :running) (not (eq status :started)))
                     collect (%control-plugin-issue plugin)))
           (issues (%control-merge-diagnostic-issues
                    control-issues
                    (getf health :issues)))
           (config (handler-case (kernel-config-data plane kernel-id)
                     (error (condition)
                       (list :error (princ-to-string condition))))))
      (list :kernel-id (getf kernel :id)
            :state state
            :plugins plugins
            :plugin-states (copy-tree (getf kernel :plugin-states))
            :service-graph (copy-tree (getf kernel :service-graph))
            :scoped-contributions
            (copy-tree (getf kernel :scoped-contributions))
            :health health
            :issues issues
            :config config))))
