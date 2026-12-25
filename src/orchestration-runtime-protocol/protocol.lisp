(in-package #:ailh-orchestration-runtime-protocol)

;;; Stable service interface for the :ORCHESTRATION-RUNTIME core service.
;;; Implementations live in the core plugin package and provide methods for
;;; these generic functions; consumers depend only on this package.

(defparameter +orchestration-runtime-context-key+
  :ailh-orchestration/runtime
  "Kernel context key for the assembled ORCHESTRATION-RUNTIME.")

(defparameter +orchestration-runtime-service-contract-version+ "1.0"
  "Contract version for the :ORCHESTRATION-RUNTIME service.")

(defgeneric orchestration-runtime-p (object)
  (:documentation "Return true when OBJECT is an orchestration runtime."))

(defmethod orchestration-runtime-p (object)
  (declare (ignore object))
  nil)

(defgeneric make-orchestration-runtime
    (&key context tool-registry tool-executor skill-catalog
          workflow-registry subagent-manager workflow-agent-factory)
  (:documentation "Create an orchestration runtime with explicit components."))

(defgeneric install-orchestration-runtime (context orchestration-runtime)
  (:documentation "Install ORCHESTRATION-RUNTIME in CONTEXT and return it."))

(defgeneric context-orchestration-runtime (context)
  (:documentation "Return the orchestration runtime installed in CONTEXT, or NIL."))

(defmethod context-orchestration-runtime (context)
  (declare (ignore context))
  nil)

(defgeneric orchestration-runtime-skill-catalog (orchestration-runtime)
  (:documentation "Return the skill catalog held by ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-runtime-tool-registry (orchestration-runtime)
  (:documentation "Return the tool registry held by ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-runtime-tool-executor (orchestration-runtime)
  (:documentation "Return the tool executor held by ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-runtime-workflow-registry (orchestration-runtime)
  (:documentation "Return the workflow registry held by ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-runtime-subagent-manager (orchestration-runtime)
  (:documentation "Return the subagent manager held by ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-runtime-workflow-agent-factory (orchestration-runtime)
  (:documentation "Return the workflow agent factory held by ORCHESTRATION-RUNTIME."))

(defgeneric (setf orchestration-runtime-workflow-agent-factory)
    (factory orchestration-runtime)
  (:documentation "Set the workflow agent factory held by ORCHESTRATION-RUNTIME."))

(defgeneric load-workflow-file (pathname)
  (:documentation "Load and validate one safe S-expression workflow descriptor file."))

(defgeneric load-workflow-registry (directories &key registry)
  (:documentation "Load workflow descriptors from DIRECTORIES into REGISTRY."))

(defgeneric orchestration-reload-skill-catalog (orchestration-runtime)
  (:documentation "Reload the runtime skill catalog and return ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-inject-skill-catalog
    (orchestration-runtime target &key force)
  (:documentation "Inject the runtime catalog into TARGET when it has skills; return event or NIL."))

(defgeneric orchestration-session-state-for (orchestration-runtime target)
  (:documentation "Return the session task/job state for TARGET, creating it lazily."))

(defgeneric orchestration-session-job-manager (state)
  (:documentation "Return the job manager held by orchestration session STATE."))

(defgeneric orchestration-register-job
    (orchestration-runtime id function
     &key kind output-limit metadata due-at interval)
  (:documentation "Register a runtime job template ID; existing session managers are updated."))

(defgeneric orchestration-run-due-jobs (orchestration-runtime target &key now)
  (:documentation "Run due runtime jobs for TARGET at NOW and return settled jobs."))

(defgeneric orchestration-runtime-report (orchestration-runtime)
  (:documentation "Return a safe deterministic report of ORCHESTRATION-RUNTIME components."))

(defgeneric orchestration-runtime-subagent-list (orchestration-runtime)
  (:documentation "Return safe metadata for all managed subagents in ORCHESTRATION-RUNTIME."))

(defgeneric orchestration-tool-definitions ()
  (:documentation "Return all model-facing orchestration tool definitions."))

(defgeneric orchestration-tool-ids ()
  (:documentation "Return all orchestration tool ids in definition order."))

(defgeneric orchestration-tool-id-p (tool-id)
  (:documentation "Return true when TOOL-ID is an orchestration product tool id."))

(defmethod orchestration-tool-id-p (tool-id)
  (declare (ignore tool-id))
  nil)

(defgeneric orchestration-register-tools (orchestration-runtime registry executor)
  (:documentation "Register orchestration tool definitions, handlers, and permissions."))

(defgeneric orchestration-cancel-subagent
    (orchestration-runtime identifier &optional reason)
  (:documentation "Cancel managed subagent IDENTIFIER and return its handle."))

(defgeneric orchestration-interrupt-subagent
    (orchestration-runtime identifier &optional reason)
  (:documentation "Interrupt managed subagent IDENTIFIER and return its handle."))

(defgeneric orchestration-skill-text (orchestration-runtime identifier)
  (:documentation "Return full lazy-loaded instructions for skill IDENTIFIER."))

(defgeneric orchestration-register-workflow (orchestration-runtime workflow)
  (:documentation "Register or replace WORKFLOW in ORCHESTRATION-RUNTIME's workflow registry."))

(defgeneric run-orchestration-workflow
    (orchestration-runtime workflow-id
     &key input target provider-id model cancellation-token run-id)
  (:documentation "Run WORKFLOW-ID on TARGET using the runtime workflow agent factory."))

(defgeneric resume-orchestration-workflow
    (orchestration-runtime workflow-id
     &key run-id target provider-id model cancellation-token)
  (:documentation "Resume WORKFLOW-ID run RUN-ID on TARGET using the runtime factory."))

(defgeneric orchestration-workflow-result-summary (result)
  (:documentation "Return a safe, deterministic plist summary for workflow run RESULT."))

(defgeneric project-jobs (target)
  (:documentation "Project durable job extension events from TARGET into latest job records."))

(defgeneric project-subagents (target)
  (:documentation "Project durable parent-visible subagent extension events from TARGET."))

(defgeneric project-orchestration-state (target)
  (:documentation "Return durable orchestration projections for TARGET."))

(defmethod project-orchestration-state (target)
  (declare (ignore target))
  nil)
