(in-package #:ailh-services)

;;; Headless profile resolution and application service facade

(defun %symbol-from-option (value)
  (and value (intern (string-upcase value) :keyword)))

(defun resolve-service-session-backend (session-directory)
  "Resolve the session backend for a CLI/service SESSION-DIRECTORY."
  (if session-directory
      (make-file-session-backend
       :directory (%resolve-profile-directory session-directory (uiop:getcwd)))
      (make-memory-session-backend)))

(defun %runtime-overrides-present-p (options)
  (or (getf options :permission-mode)
      (getf options :approval-policy)
      (getf options :add-dir)))

(defun %service-runtime-config-for-options (config options)
  (let ((args '()))
    (when (getf options :permission-mode)
      (setf args (append args (list :sandbox-mode (getf options :permission-mode)))))
    (when (getf options :approval-policy)
      (setf args (append args (list :approval-policy (getf options :approval-policy)))))
    (when (getf options :add-dir)
      (setf args (append args
                         (list :add-directories
                               (mapcar (lambda (directory)
                                         (%resolve-profile-directory directory (uiop:getcwd)))
                                       (getf options :add-dir))))))
    (handler-case
        (apply #'runtime-config-with-permission-overrides config args)
      (invalid-runtime-config (condition)
        (error 'invalid-headless-profile
               :reason (format nil "Invalid runtime permission override: ~A" condition)))
      (runtime-error (condition)
        (error 'invalid-headless-profile
               :reason (format nil "Invalid runtime permission override: ~A"
                               (runtime-error-reason condition)))))))

(defun %clone-headless-profile (profile &key runtime provider-id model
                                                system-prompt max-turns auth-token)
  (make-headless-profile
   :id (headless-profile-id profile)
   :context (headless-profile-context profile)
   :kernel (headless-profile-kernel profile)
   :plane (headless-profile-plane profile)
   :session-backend (headless-profile-session-backend profile)
   :runtime (or runtime (headless-profile-runtime profile))
   :auth-token (or auth-token (headless-profile-auth-token profile))
   :provider-id (or provider-id (headless-profile-provider-id profile))
   :model (or model (headless-profile-model profile))
   :system-prompt (or system-prompt (headless-profile-system-prompt profile))
   :max-turns (or max-turns (headless-profile-max-turns profile))
   :path (headless-profile-path profile)
   :composition (headless-profile-composition profile)
   :plugin-directories (headless-profile-plugin-directories profile)
   :effective-plist (headless-profile-effective-plist profile)))

(defun resolve-service-profile (options &optional supplied-profile)
  "Resolve a HEADLESS-PROFILE from CLI/service OPTIONS.

Returns (values profile owned-runtime). OWNED-RUNTIME is the runtime the caller
is responsible for closing, or NIL when SUPPLIED-PROFILE retains ownership."
  (let* ((profile-path (getf options :profile))
         (session-dir (getf options :session-dir))
         (provider-id (%symbol-from-option (getf options :provider-id)))
         (model (getf options :model))
         (system-prompt (getf options :system-prompt))
         (max-turns (getf options :max-turns))
         (auth-token (or (getf options :auth-token)
                         (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN")))
         (runtime-overrides-p (%runtime-overrides-present-p options))
         (base
           (let ((patches (getf options :patches))
                 (composition (getf options :composition)))
             (cond
               (supplied-profile supplied-profile)
               ((or profile-path patches composition)
                (load-headless-profile profile-path
                                       :session-directory session-dir
                                       :patches patches
                                       :composition composition))
               (t
                (make-headless-profile :id "cli"
                                       :session-backend
                                       (resolve-service-session-backend session-dir)
                                       :auth-token auth-token
                                       :provider-id provider-id
                                       :model model
                                       :system-prompt system-prompt
                                       :max-turns (or max-turns 8))))))
         (any-override-p
           (or provider-id model system-prompt max-turns auth-token runtime-overrides-p)))
    (if (not any-override-p)
        (if supplied-profile
            (values supplied-profile nil)
            (values base (headless-profile-runtime base)))
        (let* ((old-runtime (headless-profile-runtime base))
               (new-runtime
                 (if runtime-overrides-p
                     (make-runtime
                      :context (headless-profile-context base)
                      :config (%service-runtime-config-for-options
                               (runtime-config old-runtime) options))
                     old-runtime))
               (profile
                 (%clone-headless-profile
                  base
                  :runtime new-runtime
                  :provider-id provider-id
                  :model model
                  :system-prompt system-prompt
                  :max-turns max-turns
                  :auth-token auth-token)))
          (when (and runtime-overrides-p
                     (not (eq old-runtime new-runtime))
                     (not supplied-profile))
            (ailh-kernel:with-cleanup-errors-ignored
       (runtime-close old-runtime)))
          (if supplied-profile
              (if runtime-overrides-p
                  (values profile new-runtime)
                  (values profile nil))
              (values profile (headless-profile-runtime profile)))))))

(defun close-service-runtimes (runtimes)
  "Close each owned runtime in RUNTIMES, ignoring individual close errors."
  (dolist (runtime runtimes)
    (when runtime (ailh-kernel:with-cleanup-errors-ignored
       (runtime-close runtime)))))

(defclass application-component ()
  ((host :initarg :host :reader component-host)
   (profile :initarg :profile :initform nil :reader component-profile)
   (runtime :initarg :runtime :initform nil :reader component-runtime))
  (:documentation "Base class for application service components."))

(defclass application-session-service (application-component) ())
(defclass application-agent-service (application-component) ())
(defclass application-approval-service (application-component) ())
(defclass application-orchestration-service (application-component) ())
(defclass application-management-service (application-component) ())
(defclass application-diagnostics-service (application-component) ())
(defclass application-event-service (application-component) ())
(defclass application-transport-service (application-component) ())
(defclass application-export-service (application-component) ())

(defclass application-service ()
  ((host :initarg :host :reader application-service-host)
   (profile :initarg :profile :initform nil :reader application-service-profile)
   (runtime :initarg :runtime :reader application-service-runtime)
   (session :reader application-service-session-component)
   (agent :reader application-service-agent-component)
   (approval :reader application-service-approval-component)
   (orchestration :reader application-service-orchestration-component)
   (management :reader application-service-management-component)
   (diagnostics :reader application-service-diagnostics-component)
   (events :reader application-service-events-component)
   (transport :reader application-service-transport-component)
   (export :reader application-service-export-component))
  (:documentation "Application facade over control, runtime, management, observability, and export services."))

(defun %component (class service)
  (make-instance class
                 :host (application-service-host service)
                 :profile (application-service-profile service)
                 :runtime (application-service-runtime service)))

(defun make-application-service (&key host profile runtime)
  "Create an application service facade around HOST (and optional PROFILE/RUNTIME)."
  (unless host
    (setf host (make-profile-control-host profile)))
  (let* ((effective-runtime
           (or runtime
               (and profile (headless-profile-runtime profile))
               (let ((context (control-host-context host)))
                 (and context (context-runtime context)))))
         (service
           (make-instance 'application-service
                          :host host
                          :profile profile
                          :runtime effective-runtime)))
    (setf (slot-value service 'session) (%component 'application-session-service service)
          (slot-value service 'agent) (%component 'application-agent-service service)
          (slot-value service 'approval) (%component 'application-approval-service service)
          (slot-value service 'orchestration)
          (%component 'application-orchestration-service service)
          (slot-value service 'management) (%component 'application-management-service service)
          (slot-value service 'diagnostics) (%component 'application-diagnostics-service service)
          (slot-value service 'events) (%component 'application-event-service service)
          (slot-value service 'transport) (%component 'application-transport-service service)
          (slot-value service 'export) (%component 'application-export-service service))
    service))

(defun make-profile-control-host (profile &key require-auth auth-token)
  (let ((token (or auth-token
                   (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN")
                   (and profile (headless-profile-auth-token profile)))))
    (when (and require-auth (or (null token) (zerop (length token))))
      (error 'invalid-cli-arguments
             :reason "serve requires --auth-token or LISP_HARNESS_CONTROL_TOKEN."))
    (let* ((runtime (and profile (headless-profile-runtime profile)))
           (factory (and runtime (runtime-make-agent-factory runtime))))
      (if token
          (make-control-host :plane (headless-profile-plane profile)
                             :session-backend (headless-profile-session-backend profile)
                             :context (headless-profile-context profile)
                             :agent-factory factory
                             :auth-token token)
          (make-control-host :plane (headless-profile-plane profile)
                             :session-backend (headless-profile-session-backend profile)
                             :context (headless-profile-context profile)
                             :agent-factory factory)))))

(defun make-profile-application-service (profile &key require-auth auth-token)
  "Build an application service using PROFILE's context, kernel, plane, backend and runtime."
  (let* ((token (or auth-token
                    (uiop:getenv "LISP_HARNESS_CONTROL_TOKEN")
                    (headless-profile-auth-token profile)))
         (host (make-profile-control-host profile
                                          :require-auth require-auth
                                          :auth-token token)))
    (make-application-service :host host
                              :profile profile
                              :runtime (headless-profile-runtime profile))))

(defun ensure-application-service (value)
  "Coerce VALUE (an application service, profile, or control host) to an application service."
  (cond
    ((typep value 'application-service) value)
    ((typep value 'headless-profile) (make-profile-application-service value))
    ((typep value 'control-host) (make-application-service :host value))
    (t (error 'invalid-cli-arguments
              :reason (format nil "Cannot coerce ~S to an application service." value)))))

(defun %service-host (service)
  (check-type service application-service)
  (application-service-host service))

;;; Event and transport facade

(defun application-service-emit (service type data)
  "Emit a control event through SERVICE."
  (control-host-emit (%service-host service) type data))

(defun application-service-current-cursor (service)
  "Return the current control event cursor for SERVICE."
  (control-host-current-cursor (%service-host service)))

(defun application-service-follow (service &key after (limit nil))
  "Subscribe to control events after the current cursor for SERVICE."
  (control-host-follow (%service-host service)
                       :after after
                       :limit (or limit 64)))

(defun application-service-subscribe (service &key after (limit nil))
  "Subscribe to control events from SERVICE."
  (control-host-subscribe (%service-host service)
                          :after after
                          :limit (or limit 64)))

(defun application-service-subscription-poll (subscription &key (limit nil))
  "Poll control SUBSCRIPTION for new events."
  (control-subscription-poll subscription :limit limit))

(defun application-service-subscription-close (subscription)
  "Close control SUBSCRIPTION."
  (control-subscription-close subscription))

(defun application-service-snapshot (service)
  "Return a control-host snapshot for SERVICE."
  (control-host-snapshot (%service-host service)))

(defun application-service-auth-token (service)
  "Return the control host auth token configured for SERVICE, or NIL."
  (check-type service application-service)
  (control-host-auth-token (%service-host service)))

(defun application-service-control-protocol-version (service)
  "Return the control protocol version advertised by SERVICE."
  (check-type service application-service)
  (getf (control-host-capabilities (%service-host service)) :protocol-version))

(defun application-service-capabilities (service)
  "Return the control capabilities advertised by SERVICE."
  (control-host-capabilities (%service-host service)))

(defun application-service-dispatch (service request)
  "Dispatch control REQUEST through SERVICE."
  (control-host-dispatch (%service-host service) request))

(defun application-service-request (service method &key params token)
  "Send a control request METHOD to SERVICE."
  (control-host-request (%service-host service) method :params params :token token))

(defun application-service-call (service method &key params token)
  "Invoke control method METHOD on SERVICE and return the unwrapped result."
  (control-host-call (%service-host service) method :params params :token token))

(defun application-service-result (response)
  "Return the payload of response from SERVICE."
  (control-host-result response))

(defun application-service-human-command-registry (service)
  "Return the human command registry for SERVICE."
  (control-host-human-command-registry (%service-host service)))

(defun application-service-register-human-command (service name &rest args)
  "Register a human command with SERVICE."
  (apply #'control-host-register-human-command (%service-host service) name args))

(defun application-service-dispatch-human-command (service name arguments &rest args)
  "Dispatch human command NAME with ARGUMENTS through SERVICE."
  (apply #'control-host-dispatch-human-command
         (%service-host service) name arguments args))

(defun application-service-human-command-names (service)
  "Return registered human command names for SERVICE."
  (human-command-names (control-host-human-command-registry (%service-host service))))

;;; Session facade

(defun application-service-session-summaries (service &key id metadata limit)
  "Return session summaries for SERVICE."
  (control-host-session-summaries (%service-host service)
                                  :id id :metadata metadata :limit limit))

(defun application-service-session-detail (service session-id)
  "Return detailed information for session SESSION-ID."
  (control-host-session-detail (%service-host service) session-id))

(defun application-service-session-projection (service session-id &rest args)
  "Return a projection of session SESSION-ID."
  (apply #'control-host-session-projection
         (%service-host service) session-id args))

(defun application-service-session-search (service session-id text &rest args)
  "Search session SESSION-ID for TEXT."
  (apply #'control-host-session-search
         (%service-host service) session-id text args))

(defun application-service-session-create (service &key id metadata title)
  "Create a session through SERVICE using ID, METADATA, and TITLE."
  (control-host-session-create (%service-host service)
                               :id id :metadata metadata :title title))

(defun application-service-session-update (service session-id &rest args)
  "Update session SESSION-ID through SERVICE."
  (apply #'control-host-session-update (%service-host service) session-id args))

(defun application-service-session-fork (service source-id new-id &rest args)
  "Fork session SOURCE-ID into NEW-ID through SERVICE."
  (apply #'control-host-session-fork
         (%service-host service) source-id new-id args))

(defun application-service-session-export (service session-id &rest args)
  "Export session SESSION-ID through SERVICE."
  (apply #'control-host-session-export (%service-host service) session-id args))

(defun application-service-session-replay (service session-id)
  "Replay session SESSION-ID through SERVICE."
  (control-host-session-replay (%service-host service) session-id))

(defun application-service-session-resume (service session-id)
  "Resume session SESSION-ID through SERVICE."
  (control-host-session-resume (%service-host service) session-id))

(defun application-service-session-delete (service session-id)
  "Delete session SESSION-ID through SERVICE."
  (control-host-session-delete (%service-host service) session-id))

(defun application-service-session-query (service &key id metadata limit)
  "Return sessions matching ID, METADATA, and LIMIT."
  (control-host-session-query (%service-host service)
                              :id id :metadata metadata :limit limit))

(defun application-service-session-backend (service)
  "Return the session backend used by SERVICE."
  (control-host-session-backend (%service-host service)))

;;; Agent facade

(defun application-service-register-agent (service id agent &key session-id (control-approvals t))
  "Register an existing agent under ID through SERVICE."
  (control-host-register-agent (%service-host service)
                               id agent
                               :session-id session-id
                               :control-approvals control-approvals))

(defun application-service-create-agent (service &rest args)
  "Create and register an agent through SERVICE using supplied options."
  (apply #'control-host-create-agent (%service-host service) args))

(defun application-service-start-agent-prompt (service agent-id prompt &rest args)
  "Start an agent run with PROMPT through SERVICE."
  (apply #'control-host-start-agent-prompt
         (%service-host service) agent-id prompt args))

(defun application-service-prompt (service agent-id prompt &rest args)
  "Run a prompt for AGENT-ID through SERVICE."
  (apply #'control-host-prompt (%service-host service) agent-id prompt args))

(defun application-service-wait-for-run (service run-id &rest args)
  "Wait for control run RUN-ID to finish."
  (apply #'control-host-wait-for-run (%service-host service) run-id args))

(defun application-service-cancel-agent (service agent-id &rest args)
  "Cancel the active run for AGENT-ID through SERVICE."
  (apply #'control-host-cancel-agent (%service-host service) agent-id args))

(defun application-service-steer-agent (service agent-id message)
  "Send a steering MESSAGE to AGENT-ID through SERVICE."
  (control-host-steer-agent (%service-host service) agent-id message))

(defun application-service-followup-agent (service agent-id message)
  "Queue a follow-up MESSAGE for AGENT-ID through SERVICE."
  (control-host-followup-agent (%service-host service) agent-id message))

(defun application-service-unregister-agent (service agent-id)
  "Unregister AGENT-ID from SERVICE."
  (control-host-unregister-agent (%service-host service) agent-id))

(defun application-service-compact-agent (service agent-id &rest args)
  "Request context compaction for AGENT-ID through SERVICE."
  (apply #'control-host-compact-agent (%service-host service) agent-id args))

(defun application-service-agent-context (service agent-id)
  "Return the context object for AGENT-ID in SERVICE."
  (control-host-agent-context (%service-host service) agent-id))

(defun application-service-agent-event-log (service agent-id)
  "Return the event log for AGENT-ID in SERVICE."
  (control-host-agent-event-log (%service-host service) agent-id))

;;; Approval/question facade

(defun application-service-approvals (service &key (pending-only nil))
  "Return approval requests known to SERVICE, optionally only pending ones."
  (control-host-approvals (%service-host service) :pending-only pending-only))

(defun application-service-decide-approval (service request-id approved &rest args)
  "Record APPROVED decision for approval REQUEST-ID through SERVICE."
  (apply #'control-host-decide-approval
         (%service-host service) request-id approved args))

(defun application-service-request-approval (service request)
  "Request approval for a tool call through SERVICE."
  (control-host-request-approval (%service-host service) request))

(defun application-service-questions (service &key (pending-only nil))
  "Return question requests known to SERVICE, optionally only pending ones."
  (control-host-questions (%service-host service) :pending-only pending-only))

(defun application-service-ask-question (service prompt &rest args)
  "Ask an interactive question through SERVICE and return its request record."
  (apply #'control-host-ask-question (%service-host service) prompt args))

(defun application-service-answer-question (service request-id answer)
  "Answer pending question REQUEST-ID with ANSWER through SERVICE."
  (control-host-answer-question (%service-host service) request-id answer))

(defun application-service-request-question (service prompt &rest args)
  "Request an interactive question through SERVICE."
  (apply #'control-host-request-question (%service-host service) prompt args))

(defun application-service-wait-for-question (service request-id &rest args)
  "Wait for the answer to question REQUEST-ID."
  (apply #'control-host-wait-for-question
         (%service-host service) request-id args))

;;; Orchestration facade

(defun application-service-orchestration (service &key agent-id session-id)
  "Return orchestration state for SERVICE, optionally scoped to AGENT-ID and SESSION-ID."
  (control-host-orchestration (%service-host service)
                              :agent-id agent-id :session-id session-id))

(defun application-service-reload-skills (service &key agent-id)
  "Reload skill definitions through SERVICE."
  (control-host-reload-skills (%service-host service) :agent-id agent-id))

(defun application-service-orchestration-subagents (service)
  "Return managed subagent records for SERVICE."
  (control-host-orchestration-subagents (%service-host service)))

(defun application-service-cancel-subagent (service identifier &rest args)
  "Cancel subagent IDENTIFIER through SERVICE."
  (apply #'control-host-cancel-subagent (%service-host service) identifier args))

(defun application-service-run-workflow (service workflow-id &rest args)
  "Run workflow WORKFLOW-ID through SERVICE."
  (apply #'control-host-run-workflow (%service-host service) workflow-id args))

(defun application-service-resume-workflow (service workflow-id run-id &rest args)
  "Resume workflow run RUN-ID through SERVICE."
  (apply #'control-host-resume-workflow
         (%service-host service) workflow-id run-id args))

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

(defun application-service-runtime-model-report (service &key provider-id model)
  "Return the model gateway report for SERVICE."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-model-report runtime
                                       :provider-id provider-id
                                       :model model))))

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
  "Return the effective configuration data dump for SERVICE."
  (let* ((profile (application-service-profile service))
         (composition (or (and profile (headless-profile-composition profile))
                          (compose-profile :composition :headless))))
    (append (profile-composition-dump composition)
            (list :runtime (application-service-runtime-effective-config service)))))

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
          (error 'unknown-session :session-id session-id))
        (let* ((projection (application-service-session-projection
                            service session-id))
               (backend (application-service-session-backend service))
               (handle (open-session-handle backend session-id :mode :read))
               (estimated nil)
               (pressure nil))
          (unwind-protect
               (let* ((full (project-session-handle handle
                                                     :include-messages t
                                                     :include-trace nil))
                      (messages (getf full :messages))
                      (meter (make-token-meter-for-model
                              (application-service-runtime-budget-registry service)
                              (or model "default")))
                      (request (make-completion-request
                                :model (or model "default")
                                :messages messages)))
                 (setf estimated (estimate-request-tokens meter request)
                       pressure (context-budget-pressure
                                 (token-meter-budget meter) estimated)))
            (session-handle-close handle))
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
                      :pressure pressure)))))
    (list :model model-report
          :prompt prompt-report
          :session session-report)))

(defun application-service-export-otlp
    (service session-id &key endpoint headers (signal :logs) (max-records 100))
  "Export collected telemetry through SERVICE's OTLP bridge."
  (let* ((backend (application-service-session-backend service))
         (handle (open-session-handle backend session-id :mode :read)))
    (unwind-protect
         (let ((exporter (make-otlp-exporter
                          :endpoint endpoint
                          :headers headers
                          :max-records-per-request max-records)))
           (ecase signal
             (:logs (otlp-export-session-handle exporter handle))
             (:traces (otlp-export-session-handle-traces exporter handle))
             (:metrics (otlp-export-session-handle-metrics exporter handle))))
      (session-handle-close handle))))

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

;;; Plugin store and health facade

(defun %service-plugin-store (service &key plugin-dir)
  (let* ((profile (application-service-profile service))
         (profile-dirs (and profile (headless-profile-plugin-directories profile)))
         (primary (cond
                    (plugin-dir (%resolve-profile-directory plugin-dir (uiop:getcwd)))
                    (profile-dirs (first profile-dirs))
                    (t (default-plugin-directory))))
         (extras (if plugin-dir
                     profile-dirs
                     (and profile-dirs (rest profile-dirs)))))
    (make-plugin-store :directory primary :extra-directories extras)))

(defun application-service-plugin-list (service &key plugin-dir)
  "List installed plugins through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile))))
         (descriptors (plugin-store-descriptors store))
         (plugins (mapcar (lambda (descriptor)
                            (plugin-why store (plugin-descriptor-id descriptor)
                                        :kernel kernel))
                          descriptors)))
    (list :ok t
          :directory (namestring (plugin-store-directory store))
          :directories (mapcar #'namestring (plugin-store-directories store))
          :plugins plugins)))

(defun application-service-plugin-add
    (service &key path force system id factory description plugin-dir)
  "Install a plugin directory through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile))))
         (descriptor
           (if system
               (plugin-install-system store
                                      :id id :system system :factory factory
                                      :description description :force force)
               (plugin-install store path :force force))))
    (append (list :ok t :installed-p t)
            (plugin-why store (plugin-descriptor-id descriptor) :kernel kernel))))

(defun application-service-plugin-remove (service id &key plugin-dir)
  "Remove a plugin through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (removed (plugin-remove store id)))
    (list :ok t :removed-p t
          :plugin-id id
          :path (namestring removed))))

(defun application-service-plugin-why (service id &key plugin-dir)
  "Explain plugin resolution and state through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile)))))
    (plugin-why store id :kernel kernel)))

(defun application-service-plugin-doctor (service &key id plugin-dir)
  "Return plugin diagnostics for SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile)))))
    (if id
        (let* ((why (plugin-why store id :kernel kernel))
               (issues (mapcar (lambda (issue)
                                 (append (list :plugin-id (getf why :id)) issue))
                               (getf why :issues))))
          (list :ok (null issues)
                :plugins (list why)
                :issues issues))
        (plugin-doctor store :kernel kernel))))

(defun application-service-plugin-reload (service id &key plugin-dir)
  "Reload a plugin through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile)))))
    (append (list :ok t) (plugin-reload store id :kernel kernel))))

(defun application-service-plugin-restart (service id)
  "Restart a plugin through SERVICE."
  (let ((kernel (let ((profile (application-service-profile service)))
                  (and profile (headless-profile-kernel profile)))))
    (unless kernel
      (error 'invalid-cli-arguments
             :reason "plugin restart requires a profile with a kernel."))
    (append (list :ok t) (plugin-restart kernel id))))

(defun application-service-health-report (service &key plugin-dir)
  "Return the management health report for SERVICE."
  (let* ((host (%service-host service))
         (profile (application-service-profile service))
         (runtime (application-service-runtime service))
         (diagnostics (control-host-diagnostics host))
         (store (%service-plugin-store service :plugin-dir plugin-dir)))
    (management-health-report
     runtime
     :kernel (and profile (headless-profile-kernel profile))
     :control-diagnostics diagnostics
     :plugin-store store
     :composition (and profile (headless-profile-composition profile)))))

;;; Attachment ingestion facade (keeps runtime config/store out of CLI)

(defun application-service-ingest-attachments (service prompt explicit-paths)
  "Ingest text attachments into SERVICE's attachment store."
  (let ((config (application-service-runtime-config service)))
    (cli-ingest-attachments prompt explicit-paths config)))

(defun application-service-ingest-media-attachments (service image-paths file-paths)
  "Ingest multimodal attachments into SERVICE's attachment store."
  (let* ((config (application-service-runtime-config service))
         (store (application-service-runtime-attachment-store service)))
    (cli-ingest-media-attachments store image-paths file-paths config)))

;;; Orchestration slash-command service helpers

(defun application-service-plan-mode (service agent-id)
  "Return the current plan mode state for SERVICE."
  (plan-mode-state (application-service-agent-event-log service agent-id)))

(defun application-service-enter-plan-mode (service agent-id &key (reason nil))
  "Enter plan mode for SERVICE."
  (enter-plan-mode (application-service-agent-event-log service agent-id)
                   :reason (or reason "Plan mode enabled.")))

(defun application-service-exit-plan-mode (service agent-id &key (summary nil))
  "Exit plan mode for SERVICE."
  (exit-plan-mode (application-service-agent-event-log service agent-id)
                  :summary (or summary "Plan mode disabled.")))

(defun application-service-make-todo-item (content &key (status :pending))
  "Create a normalized todo item for SERVICE."
  (make-todo-item :content content :status status))

(defun application-service-todos (service agent-id)
  "Return todos tracked by SERVICE."
  (project-todos (application-service-agent-event-log service agent-id)))

(defun application-service-write-todos (service agent-id todos)
  "Replace todos tracked by SERVICE."
  (write-todos (application-service-agent-event-log service agent-id) todos))

(defun application-service-session-goal (service agent-id)
  "Return the active goal for the session associated with SERVICE."
  (session-goal (application-service-agent-event-log service agent-id)))

(defun application-service-set-session-goal (service agent-id text)
  "Set the active session goal through SERVICE."
  (set-session-goal (application-service-agent-event-log service agent-id) text))

(defun application-service-complete-session-goal (service agent-id &key (summary nil))
  "Mark the active session goal complete through SERVICE."
  (complete-session-goal (application-service-agent-event-log service agent-id)
                         :summary (or summary "Goal completed.")))

(defun application-service-continue-session-goal (service agent-id &key (reason nil))
  "Continue the active session goal through SERVICE."
  (continue-session-goal (application-service-agent-event-log service agent-id)
                         :reason (or reason "Goal continued.")))

(defun application-service-cancel-session-goal (service agent-id &key (reason nil))
  "Cancel the active goal for the session associated with SERVICE."
  (cancel-session-goal (application-service-agent-event-log service agent-id)
                       :reason (or reason "Goal cancelled.")))

(defun application-service-run-orchestration-job (service agent-id job-id)
  "Run an orchestration job through SERVICE."
  (let* ((runtime (application-service-runtime service))
         (orchestration (and runtime (runtime-orchestration runtime)))
         (log (application-service-agent-event-log service agent-id))
         (state-object (and orchestration
                            (orchestration-session-state-for orchestration log)))
         (manager (and state-object
                       (orchestration-session-job-manager state-object)))
         (job (and manager (job-manager-find manager job-id))))
    (when job
      (job-manager-run-job manager job-id)
      (values job (job-status job)))))

(defun application-service-skill-text (service skill-id)
  "Return the text of skill SKILL-ID through SERVICE."
  (let ((runtime (application-service-runtime service)))
    (and runtime (runtime-skill-text runtime skill-id))))

(defun application-service-recovery (service &key
                                                (runtime-id "application-runtime")
                                                recovery-policy
                                                runtime-lease-store
                                                checkpoint-store
                                                definition-store
                                                reconciliation-service
                                                event-store
                                                state-repository
                                                (initialize t)
                                                (run-cycle t)
                                                now)
  "Run startup recovery over SERVICE's session backend and return the recovery report.

Optional stores and policy can be injected; when omitted the recovery manager
uses its default in-memory stores and conservative default policy."
  (let* ((manager
           (make-recovery-manager
            :runtime-id runtime-id
            :session-backend (application-service-session-backend service)
            :runtime-lease-store runtime-lease-store
            :checkpoint-store checkpoint-store
            :definition-store definition-store
            :reconciliation-service reconciliation-service
            :event-store event-store
            :state-repository state-repository
            :recovery-policy (or recovery-policy (default-recovery-policy)))))
    (when initialize
      (initialize-recovery-manager manager :now now))
    (if run-cycle
        (run-recovery-cycle manager :now now)
        (recovery-status manager))))
