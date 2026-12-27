(in-package #:ailh-services)

;;; Application service diagnostics, runtime reports, config dumps, OTLP export, and reload

;;; Diagnostics, management, reports and export facade

(defun application-service-diagnostics (service &rest args)
  "Return diagnostics for SERVICE."
  (apply #'control-host-diagnostics (%service-host service) args))

(defun application-service-diagnostics-report (service &rest args)
  "Return the diagnostics report for SERVICE."
  (apply #'control-host-diagnostics-report (%service-host service) args))

(defun application-service-runtime-effective-config (service)
  "Return the effective runtime configuration for SERVICE."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-effective-config runtime))))

(defun application-service-runtime-config (service)
  "Return the runtime configuration for SERVICE, or NIL when no runtime is attached."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-config runtime))))

(defun application-service-runtime-config-schema (service)
  "Return the runtime configuration schema for SERVICE."
  (and (application-service-runtime service) (runtime-config-schema)))

(defun application-service-runtime-diagnostics (service)
  "Return runtime diagnostics for SERVICE."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-diagnostics runtime))))

(defun application-service-runtime-model-report
    (service &key provider-id model refresh-models)
  "Return the model gateway report for SERVICE.

When REFRESH-MODELS is true, HTTP providers may query their remote models
endpoint."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-model-report runtime
                                       :provider-id provider-id
                                       :model model
                                       :refresh-models refresh-models))))

(defun application-service-runtime-prompt-report (service &rest args)
  "Return the prompt report for SERVICE."
  (let ((runtime (application-service-runtime service)))
    (and runtime (apply #'runtime-prompt-report runtime args))))

(defun application-service-runtime-workspace-root (service)
  "Return the runtime workspace root path for SERVICE."
  (let ((config (application-service-runtime-config service)))
    (and config (namestring (runtime-config-workspace-root config)))))

(defun application-service-runtime-attachment-store (service)
  "Return the attachment store attached to SERVICE's runtime."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-attachment-store runtime))))

(defun application-service-runtime-budget-registry (service)
  "Return the budget registry attached to SERVICE's runtime."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-budget-registry runtime))))

(defun application-service-append-runtime-config (service data)
  (let ((effective (application-service-runtime-effective-config service)))
    (if effective
        (append (copy-list data) (list :runtime effective))
        data)))

(defun application-service-append-runtime-schema (service data)
  (let ((schema (application-service-runtime-config-schema service)))
    (if schema
        (append (copy-list data) (list :runtime-schema schema))
        data)))

(defun application-service-append-runtime-diagnostics (service data &key report-p)
  (let ((diagnostics (application-service-runtime-diagnostics service)))
    (if diagnostics
        (append (copy-list data)
                (list (if report-p :runtime-assembly :runtime) diagnostics))
        data)))

(defun application-service-dump-config-data (service)
  "Return the effective configuration data dump for SERVICE with bootstrap diagnostics.

The :PLUGIN-TREE entry is the adopted bootstrap-host effective tree when a host
is available so --dump-config reflects runtime row translation and activation."
  (let* ((profile (application-service-profile service))
         (composition (or (and profile (headless-profile-composition profile))
                          (resolve-profile
                           (load-profile (list :id "default")
                                         :composition :headless))))
         (host (application-service-bootstrap-host service))
         (diagnostics (and host
                           (bootstrap-host-diagnostics host :stage :config-dump)))
         (runtime-config (application-service-runtime-effective-config service))
         (base (copy-tree (composition-profile-dump composition)))
         (active-composition (and host (bootstrap-host-active-composition host)))
         (effective-tree (or (and host
                                  (bootstrap-host-active-plugin-tree host))
                             (and active-composition
                                  (composition-plugin-tree active-composition))
                             (getf base :plugin-tree)))
         (effective-profile (or (and active-composition
                                     (composition-configuration active-composition))
                                (getf base :effective)))
         (plugin-composition (and host
                                  (%inspect-safe-value
                                   (bootstrap-host-plugin-composition host)))))
    (let ((safe-tree (%inspect-safe-value effective-tree))
          (safe-profile (%inspect-safe-value effective-profile)))
      (setf (getf base :plugin-tree) safe-tree
            (getf base :effective) safe-profile)
      (bootstrap-redact-profile-values
       (append base
               (list :runtime runtime-config)
               (when plugin-composition
                 (list :plugin-composition plugin-composition))
               (when diagnostics
                 (list :diagnostics (%inspect-safe-value diagnostics)))
               (list :effective-config
                     (append (list :profile safe-profile
                                   :runtime runtime-config
                                   :plugin-tree safe-tree)
                             (when plugin-composition
                               (list :plugin-composition plugin-composition)))))))))

(defun application-service-dump-schema-data (service)
  "Return the runtime configuration schema data for SERVICE."
  (let ((base (profile-config-schema))
        (profile (and service (application-service-profile service))))
    (if (and profile (headless-profile-kernel profile))
        (append base
                (list :kernel
                      (application-service-result
                       (application-service-request service
                                                    :inspect/kernel-config-schema
                                                    :params nil))))
        base)))

(defun application-service-default-config-dump (&key (composition :headless))
  "Return the default configuration dump for SERVICE."
  (default-profile-config-dump :composition composition))

(defun application-service-context-report
    (service &key provider-id model session-id include-prompt include-instructions
                      (refresh t))
  "Return the context governance report for SERVICE."
  (let* ((model-report (application-service-runtime-model-report
                        service :provider-id provider-id :model model))
         (prompt-report (application-service-runtime-prompt-report
                         service
                         :include-prompt include-prompt
                         :include-instructions include-instructions
                         :refresh refresh))
         (session-report nil))
    (when session-id
      (let* ((summaries (application-service-session-summaries
                         service :id session-id :limit 1))
             (summary (first summaries)))
        (unless summary
          (error 'service-unknown-session :session-id session-id))
        (let* ((projection (application-service-session-projection
                            service session-id))
               (backend (application-service-session-backend service)))
          (multiple-value-bind (estimated pressure)
              (application-context-session-metrics
               backend session-id model
               (application-service-runtime-budget-registry service))
            (setf session-report
                  (list :id session-id
                        :title (getf summary :title)
                        :lineage (getf summary :lineage)
                        :metadata (getf summary :metadata)
                        :event-count (getf projection :event-count)
                        :message-count (getf projection :message-count)
                        :trace-length (getf projection :trace-length)
                        :token-usage (getf projection :token-usage)
                        :compaction-state (getf projection :compaction-state)
                        :estimated-tokens estimated
                        :pressure pressure))))))
    (list :model model-report
          :prompt prompt-report
          :session session-report)))

(defun application-service-export-otlp
    (service session-id &key endpoint headers (signal :logs) (max-records 100))
  "Export collected telemetry through SERVICE's OTLP bridge."
  (application-export-session-otlp
   (application-service-session-backend service)
   session-id
   :endpoint endpoint
   :headers headers
   :signal signal
   :max-records max-records))

(defun application-service-reload (service target)
  "Reload runtime capabilities through SERVICE."
  (let ((runtime (application-service-runtime service)))
    (cond
      ((member target '("all" :all) :test #'equal)
       (runtime-reload-all runtime))
      ((member target '("skills" :skills) :test #'equal)
       (runtime-reload-all runtime :skills t :mcp nil :lsp nil))
      ((member target '("mcp" :mcp) :test #'equal)
       (runtime-reload-all runtime :skills nil :mcp t :lsp nil))
      ((member target '("lsp" :lsp) :test #'equal)
       (runtime-reload-all runtime :skills nil :mcp nil :lsp t))
      (t
       (error 'invalid-cli-arguments
              :reason "reload supports all, skills, mcp, or lsp.")))))
