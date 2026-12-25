(in-package #:ailh-control)

;;; Orchestration control host service

(defun control-host-compact-agent (host agent-id &key (reason "Manual context compaction."))
  "Request on-demand context compaction for AGENT-ID and return a safe result plist."
  (check-type host control-host)
  (multiple-value-bind (agent actual-id)
      (%lookup-control-entry (control-host-plane host) :agent agent-id)
    (let ((controller (agent-context-controller agent)))
      (if (null controller)
          (list :compacted-p nil
                :agent-id actual-id
                :reason "Agent has no context controller.")
          (let* ((result (agent-compact-context controller agent :reason reason))
                 (safe (%control-data (or result (list :compacted-p nil)))))
            (control-host-emit host :agent.compacted
                               (append (list :agent-id actual-id) safe))
            (append (list :agent-id actual-id) safe))))))

(defun control-host-agent-context (host agent-id)
  "Return a safe context/usage/compaction report for AGENT-ID and its session."
  (check-type host control-host)
  (multiple-value-bind (agent actual-id)
      (%lookup-control-entry (control-host-plane host) :agent agent-id)
    (let* ((controller (agent-context-controller agent))
           (agent-report (when controller
                           (agent-context-report controller agent)))
           (session-id (%with-host-lock (host)
                         (gethash actual-id (%host-agent-sessions host))))
           (session-report nil))
      (when session-id
        (let ((handle (open-session-handle (control-host-session-backend host)
                                           session-id :mode :read)))
          (unwind-protect
               (let* ((metadata (session-handle-metadata handle))
                      (projection (project-session-handle handle
                                                          :include-messages nil
                                                          :include-trace nil)))
                 (setf session-report
                       (list :id session-id
                             :title (getf metadata :title)
                             :metadata metadata
                             :lineage (session-lineage metadata)
                             :generation (session-handle-generation handle)
                             :event-count (session-log-length (session-handle-log handle))
                             :token-usage (getf projection :token-usage)
                             :compaction-state (getf projection :compaction-state))))
            (session-handle-close handle))))
      (list :agent-id actual-id
            :provider-id (agent-provider-id agent)
            :model (agent-model agent)
            :streaming-p (agent-streaming-p agent)
            :session-id session-id
            :session session-report
            :context-report agent-report
            :token-usage (and session-report (getf session-report :token-usage))
            :compaction-state (and session-report
                                   (getf session-report :compaction-state))))))

;;; Orchestration product runtime support

(defun %validate-host-orchestration-runtime-service (value)
  (unless (typep value 'orchestration-runtime)
    (error 'invalid-control-request
           :reason (format nil "Service :orchestration-runtime must provide an ORCHESTRATION-RUNTIME, got ~S."
                           value)))
  value)

(defun %host-orchestration-runtime-from-resolver (host)
  (let ((resolver (%control-host-service-resolver host)))
    (when resolver
      (let ((value (funcall resolver
                            :orchestration-runtime
                            :contract-version
                            +orchestration-runtime-service-contract-version+)))
        (when value
          (%validate-host-orchestration-runtime-service value))))))

(defun %host-orchestration-runtime-from-kernels (host)
  (let ((plane (control-host-plane host))
        (fallback-context (control-host-context host)))
    (dolist (kernel-id (control-kernel-ids plane))
      (let* ((kernel (control-kernel-find plane kernel-id))
             (registry (and kernel (kernel-service-registry kernel))))
        (when (and registry
                   (service-registry-find registry :orchestration-runtime))
          (let ((value (service-registry-resolve
                        registry :orchestration-runtime
                        :context (or (and kernel (kernel-context kernel))
                                     fallback-context))))
            (return-from %host-orchestration-runtime-from-kernels
              (%validate-host-orchestration-runtime-service value))))))
    nil))

(defun %host-orchestration-runtime (host)
  "Return HOST's ORCHESTRATION-RUNTIME, resolving the service contract first.

Explicit host service resolvers and registered kernel service registries are
authoritative; the context binding is only a compatibility observation
fallback for hosts without a service registry."
  (or (%host-orchestration-runtime-from-resolver host)
      (%host-orchestration-runtime-from-kernels host)
      (context-orchestration-runtime (control-host-context host))))

(defun %host-project-orchestration (host target)
  (declare (ignore host))
  (project-orchestration-state target))

(defun control-host-agent-event-log (host agent-id)
  "Return the event log for attached control agent AGENT-ID."
  (check-type host control-host)
  (multiple-value-bind (agent actual)
      (%lookup-control-entry (control-host-plane host) :agent agent-id)
    (declare (ignore actual))
    (agent-event-log agent)))

(defun control-host-orchestration (host &key agent-id session-id)
  "Return safe orchestration state for an agent/session plus runtime report."
  (check-type host control-host)
  (let* ((orchestration (%host-orchestration-runtime host))
         (runtime-report (and orchestration
                              (orchestration-runtime-report orchestration)))
         (agent nil)
         (actual-agent-id nil)
         (actual-session-id session-id)
         (state nil))
    (when agent-id
      (multiple-value-bind (found actual)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (setf agent found
              actual-agent-id actual))
      (unless actual-session-id
        (setf actual-session-id
              (%with-host-lock (host)
                (gethash actual-agent-id (%host-agent-sessions host))))))
    (cond
      ((and agent (agent-event-log agent))
       (setf state (project-orchestration-state (agent-event-log agent))))
      (actual-session-id
       (let ((handle (open-session-handle (control-host-session-backend host)
                                          actual-session-id :mode :read)))
         (unwind-protect
              (setf state (project-orchestration-state handle))
           (session-handle-close handle)))))
    (list :agent-id actual-agent-id
          :session-id actual-session-id
          :state state
          :runtime runtime-report)))

(defun control-host-reload-skills (host &key agent-id)
  "Reload the runtime skill catalog and refresh the attached agent instruction."
  (check-type host control-host)
  (let* ((orchestration (%host-orchestration-runtime host))
         (agent nil)
         (actual-agent-id nil))
    (unless orchestration
      (error 'invalid-control-request
             :reason "No orchestration runtime is installed in the host context."))
    (orchestration-reload-skill-catalog orchestration)
    (when agent-id
      (multiple-value-bind (found actual)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (setf agent found actual-agent-id actual))
      (when (and agent (agent-event-log agent))
        (orchestration-inject-skill-catalog orchestration
                                            (agent-event-log agent)
                                            :force t)))
    (list :reloaded-p t
          :agent-id actual-agent-id
          :runtime (orchestration-runtime-report orchestration))))

(defun control-host-orchestration-subagents (host)
  "Return safe metadata for managed subagents in HOST's runtime."
  (check-type host control-host)
  (let ((orchestration (%host-orchestration-runtime host)))
    (if orchestration
        (orchestration-runtime-subagent-list orchestration)
        '())))

(defun control-host-cancel-subagent (host identifier &key interrupt reason)
  "Cancel or interrupt managed subagent IDENTIFIER and return its status plist."
  (check-type host control-host)
  (let* ((orchestration (%host-orchestration-runtime host))
         (manager (and orchestration
                       (orchestration-runtime-subagent-manager orchestration))))
    (unless manager
      (error 'invalid-control-request
             :reason "No subagent manager is installed in the host context."))
    (if interrupt
        (orchestration-interrupt-subagent orchestration identifier reason)
        (orchestration-cancel-subagent orchestration identifier reason))
    (let* ((manager-list (orchestration-runtime-subagent-list orchestration))
           (status (or (getf (find identifier manager-list
                                   :key (lambda (entry) (getf entry :name))
                                   :test #'equal)
                             :status)
                       :unknown)))
      (list :interrupted-p (not (null interrupt))
            :cancelled-p (not (null (null interrupt)))
            :identifier identifier
            :status status
            :handle-status status))))

(defun %host-workflow-target (host &key agent-id session-id)
  (let ((agent nil)
        (actual-agent-id nil)
        (handle nil))
    (when agent-id
      (multiple-value-bind (found actual)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (setf agent found actual-agent-id actual))
      (setf session-id (or session-id
                           (%with-host-lock (host)
                             (gethash actual-agent-id (%host-agent-sessions host)))))
      (when (and agent (agent-event-log agent))
        (return-from %host-workflow-target
          (values (agent-event-log agent)
                  (agent-provider-id agent)
                  (agent-model agent)
                  session-id
                  nil))))
    (let ((effective-session (or session-id
                                 (%with-host-lock (host)
                                   (%host-generate-session-id host)))))
      (setf handle (open-session-handle (control-host-session-backend host)
                                        effective-session :mode :write))
      (values handle nil nil effective-session handle))))

(defun control-host-run-workflow (host workflow-id &key (input "")
                                                    agent-id session-id
                                                    provider-id model run-id)
  "Run WORKFLOW-ID against an agent session log or durable session handle."
  (check-type host control-host)
  (let ((orchestration (%host-orchestration-runtime host)))
    (unless orchestration
      (error 'invalid-control-request
             :reason "No orchestration runtime is installed in the host context."))
    (multiple-value-bind (target agent-provider agent-model actual-session handle)
        (%host-workflow-target host :agent-id agent-id :session-id session-id)
      (unwind-protect
           (let* ((effective-provider (or provider-id agent-provider))
                  (effective-model (or model agent-model))
                  (result (run-orchestration-workflow
                           orchestration workflow-id
                           :input input
                           :target target
                           :provider-id effective-provider
                           :model effective-model
                           :run-id run-id))
                  (summary (orchestration-workflow-result-summary result)))
             (append (list :session-id actual-session) summary))
        (when handle
          (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close handle)))))))

(defun control-host-resume-workflow (host workflow-id run-id
                                     &key agent-id session-id provider-id model)
  "Resume durable workflow run RUN-ID for WORKFLOW-ID."
  (check-type host control-host)
  (unless (and (stringp run-id) (plusp (length run-id)))
    (error 'invalid-control-request
           :reason "Workflow resume requires a non-empty :RUN-ID."))
  (let ((orchestration (%host-orchestration-runtime host)))
    (unless orchestration
      (error 'invalid-control-request
             :reason "No orchestration runtime is installed in the host context."))
    (multiple-value-bind (target agent-provider agent-model actual-session handle)
        (%host-workflow-target host :agent-id agent-id :session-id session-id)
      (unwind-protect
           (let* ((effective-provider (or provider-id agent-provider))
                  (effective-model (or model agent-model))
                  (result (resume-orchestration-workflow
                           orchestration workflow-id
                           :run-id run-id
                           :target target
                           :provider-id effective-provider
                           :model effective-model))
                  (summary (orchestration-workflow-result-summary result)))
             (append (list :session-id actual-session) summary))
        (when handle
          (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close handle)))))))

;;; Diagnostics
