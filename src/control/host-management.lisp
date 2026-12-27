(in-package #:ailh-control)

;;; Host environment inspection and public inspect/diagnostics views

(defun %control-host-environment-data (host)
  (let ((provider (%control-host-environment-provider host)))
    (and provider (funcall provider))))

(defun %control-host-state-rows (states)
  (mapcar (lambda (state)
            (list :plugin-id (getf state :id)
                  :status (getf state :status)
                  :service-providers (copy-tree (getf state :service-providers))
                  :service-contracts (copy-tree (getf state :service-contracts))))
          states))

(defun %control-host-waiting-rows (states)
  (loop for state in states
        for waiting = (copy-tree (getf state :waiting-reasons))
        for degraded = (copy-tree (getf state :degraded-reasons))
        when (or waiting degraded)
          collect (list :plugin-id (getf state :id)
                        :status (getf state :status)
                        :waiting-reasons waiting
                        :degraded-reasons degraded)))

(defun %control-host-kernel-states (host)
  (handler-case
      (kernel-plugin-states-data (control-host-plane host))
    (error () '())))

(defun control-host-plugin-tree (host)
  "Return the bootstrap-host effective plugin tree exposed through HOST, if any."
  (check-type host control-host)
  (copy-tree (getf (%control-host-environment-data host) :plugin-tree)))

(defun control-host-service-providers (host)
  "Return service provider diagnostics for HOST's kernel and bootstrap host."
  (check-type host control-host)
  (let* ((environment (%control-host-environment-data host))
         (providers (getf environment :service-providers)))
    (if providers
        (copy-tree providers)
        (%control-host-state-rows (%control-host-kernel-states host)))))

(defun control-host-waiting-reasons (host)
  "Return plugin waiting/degraded reasons exposed through HOST."
  (check-type host control-host)
  (let* ((environment (%control-host-environment-data host))
         (reasons (getf environment :waiting-reasons)))
    (if reasons
        (copy-tree reasons)
        (%control-host-waiting-rows (%control-host-kernel-states host)))))

(defun control-host-effective-config (host)
  "Return the effective profile/runtime/plugin configuration exposed through HOST."
  (check-type host control-host)
  (copy-tree (getf (%control-host-environment-data host) :effective-config)))

(defun control-host-composition (host)
  "Return the active RFC-0005 composition exposed through HOST, if any."
  (check-type host control-host)
  (copy-tree (getf (%control-host-environment-data host) :composition)))

(defun control-host-lock-manifest (host)
  "Return the active composition lock manifest exposed through HOST, if any."
  (check-type host control-host)
  (copy-tree (getf (%control-host-environment-data host) :lock-manifest)))

(defun control-host-plugin-composition (host)
  "Return the effective plugin composition exposed through HOST, if any."
  (check-type host control-host)
  (copy-tree (getf (%control-host-environment-data host) :plugin-composition)))

(defun control-host-health (host)
  "Return combined kernel and bootstrap-host health for HOST."
  (check-type host control-host)
  (let* ((diagnostics (control-host-diagnostics host))
         (kernel-health (copy-tree (getf diagnostics :health)))
         (bootstrap-health (copy-tree (getf diagnostics :bootstrap-health))))
    (list :ok (and (or (null kernel-health) (getf kernel-health :ok))
                   (or (null bootstrap-health) (getf bootstrap-health :ok)))
          :kernel-health kernel-health
          :bootstrap-health bootstrap-health
          :issues (copy-tree (getf diagnostics :issues)))))

(defun %control-plugin-issue (plugin)
  (let* ((state (getf plugin :status))
         (waiting-reasons (getf plugin :waiting-reasons))
         (degraded-reasons (getf plugin :degraded-reasons))
         (blocked-p (and (eq state :resolved) (not (null waiting-reasons))))
         (degraded-p (and (eq state :activated) (not (null degraded-reasons))))
         (reasons (cond (blocked-p waiting-reasons)
                        (degraded-p degraded-reasons)
                        (t nil)))
         (issue-kind (cond
                       (blocked-p :waiting-for-services)
                       (degraded-p :degraded-services)
                       ((eq state :failed) :plugin-failed)
                       (t :not-started)))
         (message
           (cond
             (blocked-p
              (format nil "Plugin ~S is awaiting required services/dependencies in state ~S."
                      (getf plugin :id) state))
             (degraded-p
              (format nil "Plugin ~S is degraded due to missing optional services."
                      (getf plugin :id)))
             (t
              (format nil "Plugin ~S is ~S." (getf plugin :id) state)))))
    (append (list :plugin-id (getf plugin :id)
                  :issue issue-kind
                  :status state
                  :state state
                  :message message)
            (when (and reasons (or blocked-p degraded-p))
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
                   for plugin-state = (or (getf plugin :state) (getf plugin :status))
                   when (and (eq state :running)
                             (or (not (eq plugin-state :activated))
                                 (getf plugin :degraded-reasons)))
                     collect (%control-plugin-issue plugin)))
           (issues (%control-merge-diagnostic-issues
                    control-issues
                    (getf health :issues)))
           (config (handler-case (kernel-config-data plane kernel-id)
                     (error (condition)
                       (list :error (princ-to-string condition)))))
           (environment (%control-host-environment-data host))
           (states (%control-host-kernel-states host))
           (service-providers
             (or (getf environment :service-providers)
                 (%control-host-state-rows states)))
           (waiting-reasons
             (or (getf environment :waiting-reasons)
                 (%control-host-waiting-rows states))))
      (list :kernel-id (getf kernel :id)
            :state state
            :plugins plugins
            :plugin-states (copy-tree (getf kernel :plugin-states))
            :service-graph (copy-tree (getf kernel :service-graph))
            :scoped-contributions
            (copy-tree (getf kernel :scoped-contributions))
            :health health
            :issues issues
            :config config
            :plugin-tree (copy-tree (getf environment :plugin-tree))
            :plugin-composition (copy-tree (getf environment :plugin-composition))
            :composition (copy-tree (getf environment :composition))
            :lock-manifest (copy-tree (getf environment :lock-manifest))
            :composition-plan
            (copy-tree (getf environment :composition-plan))
            :service-providers (copy-tree service-providers)
            :waiting-reasons (copy-tree waiting-reasons)
            :effective-config (copy-tree (getf environment :effective-config))
            :bootstrap-health (copy-tree (getf environment :health))
            :bootstrap-diagnostics (copy-tree (getf environment :diagnostics))))))
