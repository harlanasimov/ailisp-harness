(in-package #:ailh-services)

;;; Health reporting and manual reload/restart diagnostics

(defun %format-plugin-reasons (reasons)
  (loop for reason in reasons
        collect (cond
                  ((and (listp reason) (getf reason :plugin-id))
                   (format nil "dependency ~S ~A (status ~S)"
                           (getf reason :plugin-id)
                           (or (getf reason :kind) :unavailable)
                           (getf reason :status)))
                  ((and (listp reason) (getf reason :plugin-id))
                   (format nil "dependency ~S ~A"
                           (getf reason :plugin-id)
                           (or (getf reason :kind) :unavailable)))
                  (t (format nil "~S" reason)))))

(defun %plugin-state-issue (plugin-id state &key waiting-reasons degraded-reasons error)
  (let* ((blocked-p (and (eq state :resolved) (not (null waiting-reasons))))
         (degraded-p (and (eq state :activated) (not (null degraded-reasons))))
         (reasons (cond (blocked-p waiting-reasons)
                        (degraded-p degraded-reasons)
                        (t (or waiting-reasons degraded-reasons))))
         (reason-text (and reasons (%format-plugin-reasons reasons)))
         (base
           (cond
             (blocked-p
              (list :issue :waiting-for-services
                    :message
                    (if reason-text
                        (format nil "Kernel is running but plugin ~S is ~S awaiting required services/dependencies (~A)."
                                plugin-id state reason-text)
                        (format nil "Kernel is running but plugin ~S is ~S awaiting required services/dependencies."
                                plugin-id state))))
             (degraded-p
              (list :issue :degraded-services
                    :message
                    (if reason-text
                        (format nil "Kernel is running but plugin ~S is ~S degraded by missing optional services (~A)."
                                plugin-id state reason-text)
                        (format nil "Kernel is running but plugin ~S is ~S degraded by missing optional services."
                                plugin-id state))))
             ((eq state :failed)
              (list :issue :plugin-failed
                    :message
                    (if error
                        (format nil "Plugin ~S failed: ~A." plugin-id error)
                        (format nil "Plugin ~S failed." plugin-id))
                    :error error))
             (t
              (list :issue :not-started
                    :message
                    (format nil "Kernel is running but plugin ~S is ~S."
                            plugin-id state))))))
    (append base
            (list :state state :status state)
            (when (and reasons (or blocked-p degraded-p))
              (list :reasons (copy-tree reasons))))))


(defun %health-format-code (code)
  (if (keywordp code)
      (string-downcase (symbol-name code))
      code))

(defun %ensure-health-runtime (runtime)
  (unless (typep runtime 'runtime)
    (error 'management-health-error
           :reason (format nil "Expected a RUNTIME instance, got ~S." runtime)))
  runtime)

(defun runtime-health-report (runtime)
  "Return a safe health report for RUNTIME."
  (%ensure-health-runtime runtime)
  (let* ((diagnostics (runtime-diagnostics runtime))
         (issues (copy-list (getf diagnostics :issues)))
         (closed (runtime-closed-p runtime)))
    (when closed
      (setf issues (append issues (list (list :kind :runtime
                                              :issue :closed
                                              :message "Runtime has been closed.")))))
    (list :ok (and (getf diagnostics :ok) (not closed))
          :status (if (and (getf diagnostics :ok) (not closed))
                      :healthy
                      :degraded)
          :closed-p closed
          :diagnostics diagnostics
          :issues issues)))

(defun %kernel-health-summary (kernel &optional control-diagnostics)
  (cond
    (control-diagnostics
     (list :available-p t
           :state (getf control-diagnostics :state)
           :plugins (copy-tree (getf control-diagnostics :plugins))
           :plugin-states
           (copy-tree (getf control-diagnostics :plugin-states))
           :service-graph
           (copy-tree (getf control-diagnostics :service-graph))
           :scoped-contributions
           (copy-tree (getf control-diagnostics :scoped-contributions))
           :health (copy-tree (getf control-diagnostics :health))
           :issues (copy-tree (getf control-diagnostics :issues))
           :config (copy-tree (getf control-diagnostics :config))))
    (kernel
     (let* ((snapshot (make-kernel-snapshot kernel))
            (plugins (mapcar (lambda (info)
                               (list :id (plugin-info-id info)
                                     :name (plugin-info-name info)
                                     :version (plugin-info-version info)
                                     :status (plugin-info-status info)
                                     :state (plugin-info-state info)
                                     :dependencies (copy-list
                                                    (plugin-info-dependencies info))
                                     :optional-dependencies
                                     (copy-list
                                      (plugin-info-optional-dependencies info))
                                     :waiting-reasons
                                     (copy-tree
                                      (plugin-info-waiting-reasons info))
                                     :degraded-reasons
                                     (copy-tree
                                      (plugin-info-degraded-reasons info))
                                     :service-providers
                                     (copy-tree
                                      (plugin-info-service-providers info))
                                     :owned-resources
                                     (copy-tree
                                      (plugin-info-owned-resources info))))
                             (kernel-snapshot-plugins snapshot)))
            (health (handler-case
                        (kernel-health-check kernel)
                      (error (condition)
                        (list :ok nil
                              :waiting-plugins '()
                              :degraded-plugins '()
                              :issues
                              (list (list :plugin-id nil
                                          :issue :health-check-error
                                          :message (princ-to-string condition)))
                              :plugins '()))))
            (issues '()))
       (let ((running-p (eq (kernel-snapshot-state snapshot) :running)))
         (dolist (plugin plugins)
           (let* ((status (getf plugin :status))
                  (health-entry
                    (find (getf plugin :id) (getf health :plugins)
                          :key (lambda (entry) (getf entry :id))
                          :test #'eq)))
             (when (or (eq status :failed)
                       (and running-p (not (eq status :activated))))
               (push (append
                      (list :plugin-id (getf plugin :id))
                      (%plugin-state-issue
                       (getf plugin :id)
                       status
                       :waiting-reasons (getf plugin :waiting-reasons)
                       :degraded-reasons (getf plugin :degraded-reasons)
                       :error (getf health-entry :error)))
                     issues)))))
       (append (list :available-p t
                     :state (kernel-snapshot-state snapshot)
                     :plugins plugins
                     :plugin-states
                     (copy-tree (kernel-snapshot-plugin-states snapshot))
                     :service-graph
                     (copy-tree (kernel-snapshot-service-graph snapshot))
                     :scoped-contributions
                     (copy-tree
                      (kernel-snapshot-scoped-contributions snapshot))
                     :health health
                     :issues (nreverse issues)
                     :config nil))))
    (t (list :available-p nil :state nil :plugins '() :issues '() :config nil))))

(defun %composition-health-summary (composition)
  (when composition
    (check-type composition composition)
    (list :composition (composition-id composition)
          :profile (composition-id composition)
          :profile-version (composition-profile-version composition)
          :source (composition-source composition)
          :state (composition-state composition)
          :environment-name (composition-environment-name composition)
          :bundles (composition-bundles composition)
          :plugins (composition-plugins composition)
          :activation-order (composition-activation-order composition)
          :governance (composition-governance-report composition)
          :layers (mapcar (lambda (layer)
                            (list :kind (composition-layer-kind layer)
                                  :name (config-layer-name layer)
                                  :priority (config-layer-priority layer)
                                  :source (config-layer-source layer)
                                  :source-id (composition-layer-source-id layer)))
                          (composition-configuration-layers composition))
          :lock-manifest (composition-lock-manifest-to-plist
                          (composition-lock-manifest composition)))))

(defun management-health-report (runtime &key kernel control-diagnostics
                                            plugin-store composition
                                            builtin-catalog
                                            bootstrap-diagnostics)
  "Return a combined health report for runtime, kernel/plugins, RFC-0005 composition, and bootstrap diagnostics."
  (%ensure-health-runtime runtime)
  (let* ((runtime-report (runtime-health-report runtime))
         (kernel-summary (%kernel-health-summary kernel control-diagnostics))
         (plugin-report (and plugin-store
                             (plugin-doctor plugin-store
                                            :kernel kernel
                                            :builtin-catalog builtin-catalog)))
         (issues (copy-list (getf runtime-report :issues))))
    (dolist (issue (getf kernel-summary :issues))
      (push (append (list :kind :plugin) (copy-tree issue)) issues))
    (dolist (issue (getf plugin-report :issues))
      (push (append (list :kind :plugin-store) (copy-tree issue)) issues))
    (when bootstrap-diagnostics
      (dolist (issue (getf bootstrap-diagnostics :issues))
        (push (append (list :kind :bootstrap) (copy-tree issue)) issues)))
    (let ((sorted (nreverse issues)))
      (list :ok (null sorted)
            :status (if (null sorted) :healthy :degraded)
            :runtime runtime-report
            :kernel kernel-summary
            :plugins plugin-report
            :bootstrap bootstrap-diagnostics
            :composition (%composition-health-summary composition)
            :issues sorted))))

(defun runtime-reload-all (runtime &key (skills t) (mcp t) (lsp t))
  "Manually reload runtime layers: skill catalog, MCP servers, and LSP servers."
  (%ensure-health-runtime runtime)
  (let* ((skill-result
           (when skills
             (handler-case
                 (progn (runtime-reload-skill-catalog runtime)
                        (list :reloaded-p t :kind :skills))
               (error (condition)
                 (list :reloaded-p nil :kind :skills
                       :error (princ-to-string condition))))))
         (mcp-result (and mcp (runtime-reload-mcp runtime)))
         (lsp-result (and lsp (runtime-reload-lsp runtime)))
         (results (remove nil (list skill-result mcp-result lsp-result)))
         (failures (remove-if (lambda (result)
                                (or (getf result :reloaded-p)
                                    (member (getf result :reason)
                                            '(:not-configured)
                                            :test #'eq)))
                              results)))
    (list :ok (null failures)
          :reloaded-p (and results
                           (every (lambda (result)
                                    (or (getf result :reloaded-p)
                                        (member (getf result :reason)
                                                '(:not-configured)
                                                :test #'eq)))
                                  results)
                           t)
          :skills skill-result
          :mcp mcp-result
          :lsp lsp-result
          :results results)))

(defun format-health-report (report)
  "Format a management health report as readable text."
  (with-output-to-string (stream)
    (format stream "Health: ~A (~A)~%"
            (if (getf report :ok) "ok" "degraded")
            (getf report :status))
    (let* ((runtime (getf report :runtime))
           (diagnostics (getf runtime :diagnostics))
           (kernel (getf report :kernel))
           (plugins (getf report :plugins)))
      (format stream "Tools: ~D registered~%"
              (length (or (getf (getf diagnostics :tools) :registered) '())))
      (when (getf diagnostics :mcp)
        (format stream "MCP servers:~%")
        (dolist (entry (getf diagnostics :mcp))
          (format stream "  ~A [~A] ready=~A tools=~D~@[ error=~A~]~%"
                  (getf entry :id) (getf entry :status)
                  (getf entry :ready-p) (length (getf entry :tools))
                  (getf entry :last-error))))
      (when (getf diagnostics :lsp)
        (format stream "LSP servers:~%")
        (dolist (entry (getf diagnostics :lsp))
          (format stream "  ~A [~A] ready=~A~@[ error=~A~]~%"
                  (getf entry :id) (getf entry :status)
                  (getf entry :ready-p) (getf entry :last-error))))
      (let* ((readiness (getf diagnostics :readiness))
             (web (and readiness (getf readiness :web))))
        (when web
          (let ((fetch (getf web :fetch))
                (search (getf web :search)))
            (format stream "Web readiness: fetch=~A~@[ (~A)~] search=~A~@[ backend=~A~]~@[ reason=~A~]~%"
                    (getf fetch :status) (getf fetch :reason)
                    (getf search :status) (getf search :backend)
                    (getf search :reason))
            (when (getf fetch :message)
              (format stream "  web_fetch: ~A~%" (getf fetch :message)))
            (when (and (getf search :degraded-p) (getf search :message))
              (format stream "  web_search: ~A~%" (getf search :message))))))
      (when (getf kernel :available-p)
        (format stream "Kernel: ~A plugins=~D~%"
                (getf kernel :state) (length (getf kernel :plugins)))
        (dolist (plugin (getf kernel :plugins))
          (format stream "  ~A [~A] version=~A~%"
                  (getf plugin :id) (getf plugin :status)
                  (getf plugin :version))
          (dolist (reason (getf plugin :waiting-reasons))
            (format stream "    waiting: ~A~%" (getf reason :kind))
            (when (getf reason :service-id)
              (format stream "      service=~A reason=~A~%"
                      (getf reason :service-id) (getf reason :reason))))
          (dolist (reason (getf plugin :degraded-reasons))
            (format stream "    degraded: ~A~%" (getf reason :kind))
            (when (getf reason :service-id)
              (format stream "      service=~A reason=~A~%"
                      (getf reason :service-id) (getf reason :reason)))))
        (let* ((graph (getf kernel :service-graph))
               (services (getf graph :services))
               (missing-required (getf graph :missing-required))
               (missing-optional (getf graph :missing-optional)))
          (when graph
            (format stream "Kernel services: ~D registered, ~D missing required, ~D missing optional~%"
                    (length services)
                    (length missing-required)
                    (length missing-optional))
            (dolist (service services)
              (unless (getf service :available-p)
                (format stream "  service ~A unavailable: ~A provider=~A~%"
                        (getf service :id) (getf service :reason)
                        (getf service :provider-id)))))
            (when (getf kernel :scoped-contributions)
              (format stream "Scoped contribution scopes: ~D~%"
                      (length (getf kernel :scoped-contributions))))
            (dolist (issue (getf (getf kernel :health) :issues))
              (format stream "  health issue [~A] ~A~%"
                      (getf issue :issue)
                      (or (getf issue :message) (getf issue :plugin-id))))))
      (when plugins
        (format stream "Plugin store: ~D plugin~:P installed~%"
                (length (getf plugins :plugins))))
      (when (getf report :composition)
        (format stream "Profile composition: ~A layers=~D~%"
                (getf (getf report :composition) :composition)
                (length (getf (getf report :composition) :layers))))
      (when (getf report :bootstrap)
        (format stream "Bootstrap diagnostics: ~A (~D issue~:P)~%"
                (if (getf (getf report :bootstrap) :ok) "ok" "failed")
                (length (getf (getf report :bootstrap) :issues))))
      (if (null (getf report :issues))
          (format stream "Issues: none~%")
          (progn
            (format stream "Issues (~D):~%" (length (getf report :issues)))
            (dolist (issue (getf report :issues))
              (format stream "  - [~A] ~A~@[ (~A)~]~@[ [~A]~] ~@[~A~]~%"
                      (getf issue :kind)
                      (or (getf issue :plugin-id)
                          (getf issue :id)
                          (getf issue :issue))
                      (getf issue :issue)
                      (%health-format-code (getf issue :code))
                      (getf issue :message))))))))

(defun format-plugin-report (report)
  "Format plugin list/why/doctor/reload data as readable text."
  (with-output-to-string (stream)
    (cond
      ((and (listp report) (getf report :plugins) (listp (getf report :plugins)))
       (dolist (entry (getf report :plugins))
         (format stream "~A system=~A source=~A status=~A issues=~D~%"
                 (getf entry :id) (getf entry :system)
                 (or (getf entry :source-type) :external)
                 (or (getf entry :status) :not-loaded)
                 (length (getf entry :issues))))
       (unless (getf report :ok)
         (format stream "Plugin issues:~%")
         (dolist (issue (getf report :issues))
           (format stream "  - ~A: ~A~@[ [~A]~]~@[ (~A)~]~%"
                   (getf issue :plugin-id) (getf issue :issue)
                   (%health-format-code (getf issue :code))
                   (getf issue :message)))))
      ((and (listp report) (getf report :id))
       (format stream "Plugin ~A~%  source: ~A~%  system: ~A~%  factory: ~A (~A)~%  manifest: ~A~%  system-available: ~A~%  system-loaded: ~A~%  registered: ~A~%  status: ~A~%"
               (getf report :id)
               (or (getf report :source-type) :external)
               (getf report :system)
               (getf report :factory) (getf report :factory-status)
               (or (getf report :manifest) "-")
               (getf report :system-available-p)
               (getf report :system-loaded-p)
               (getf report :registered-p)
               (or (getf report :status) :not-loaded))
       (unless (null (getf report :permissions))
         (format stream "  permissions: ~{~A~^, ~}~%"
                 (getf report :permissions)))
       (when (getf report :protected-services)
         (format stream "  protected-services: ~{~A~^, ~}~%"
                 (mapcar (lambda (contract)
                           (format nil "~A(~A)"
                                   (getf contract :id)
                                   (getf contract :permission)))
                         (getf report :protected-services))))
       (dolist (issue (getf report :issues))
         (format stream "  issue: ~A~@[ — ~A~]~%"
                 (getf issue :issue) (getf issue :message))))
      ((and (listp report) (getf report :ok))
       (format stream "Ok: ~A~@[ reloaded=~A~]~@[ replaced=~A~]~@[ status=~A~]~@[ transaction=~A~]~%"
               (getf report :ok) (getf report :reloaded-p)
               (getf report :replaced-p) (getf report :status)
               (getf report :transaction-status)))
      (t
       (format stream "~S~%" report)))
    report))
