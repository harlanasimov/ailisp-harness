(in-package #:ailh-control)

(defun %host-append-extension-event (host agent-id kind data)
  (let ((agent (ailh-kernel:with-best-effort-value (nil)
       (control-agent-find (control-host-plane host) agent-id))))
    (when agent
      (session-log-append (agent-event-log agent)
                          (make-extension-event
                           :kind kind
                           :data (%control-data data)
                           :source "control-human-command"))
      (%host-flush-agent-handle host agent-id))))

(defun control-host-register-human-command (host name &key description usage handler source)
  "Register a plugin/CLI human command on HOST's command registry."
  (check-type host control-host)
  (register-human-command (control-host-human-command-registry host)
                          name
                          :description description
                          :usage usage
                          :handler handler
                          :source source))

(defun control-host-dispatch-human-command (host name arguments &key agent-id context)
  "Dispatch slash command NAME with ARGUMENTS on HOST without touching model messages.

Emits :HUMAN-COMMAND.STARTED/:HUMAN-COMMAND.FINISHED/:HUMAN-COMMAND.FAILED
events and records matching extension events in the attached agent session log."
  (check-type host control-host)
  (unless (and (stringp name) (plusp (length name)))
    (error 'invalid-control-request
           :reason "Human command name must be a non-empty string."))
  (unless (or (null arguments) (stringp arguments))
    (error 'invalid-control-request
           :reason "Human command arguments must be a string or NIL."))
  (unless (or (null context) (control-message-safe-p context))
    (error 'invalid-control-request
           :reason "Human command context must be safe wire data."))
  (let* ((command-name (string-downcase (string-left-trim "/" name)))
         (arguments (or arguments ""))
         (base (list :command command-name
                     :arguments arguments
                     :agent-id agent-id)))
    (control-host-emit host :human-command.started base)
    (%host-append-extension-event host agent-id :human-command
                                  (append (list :phase :started) base))
    (handler-case
        (let* ((result
                 (dispatch-human-command
                  (control-host-human-command-registry host)
                  command-name
                  arguments
                  (append (list :host host
                                :agent-id agent-id)
                          (copy-list context))))
               (output (getf result :output))
               (finished (append base
                                 (list :ok-p t
                                       :action (getf result :action)
                                       :output (and output (%control-bounded-text output 4096))))))
          (control-host-emit host :human-command.finished finished)
          (%host-append-extension-event host agent-id :human-command
                                        (append (list :phase :finished) finished))
          result)
      (error (condition)
        (let ((failed (append base
                              (list :ok-p nil
                                    :condition (%condition-text condition)
                                    :condition-type (%condition-type condition)))))
          (control-host-emit host :human-command.failed failed)
          (%host-append-extension-event host agent-id :human-command
                                        (append (list :phase :failed) failed))
          (error condition))))))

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

;;; Orchestration productization (M23)

(defun %host-orchestration-runtime (host)
  (context-orchestration-runtime (control-host-context host)))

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
    (let ((handle (or (subagent-manager-find manager identifier)
                      (error 'unknown-managed-subagent :identifier identifier))))
      (if interrupt
          (orchestration-interrupt-subagent orchestration identifier reason)
          (orchestration-cancel-subagent orchestration identifier reason))
      (list :interrupted-p (not (null interrupt))
            :cancelled-p (not (null (null interrupt)))
            :identifier identifier
            :status (let ((manager-list (orchestration-runtime-subagent-list
                                         orchestration)))
                      (or (getf (find identifier manager-list
                                      :key (lambda (entry) (getf entry :name))
                                      :test #'equal)
                                :status)
                          :unknown))
            :handle-status (managed-subagent-status handle)))))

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
