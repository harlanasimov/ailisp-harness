(in-package #:ailh-services)

;;; Application service control-host facade (events, sessions, agents, approvals, orchestration)

;;; Event and transport facade

(defun application-service-emit (service type data)
  "Emit a control event through SERVICE."
  (control-host-emit (%service-host service) type data))

(defun application-service-current-cursor (service)
  "Return the current control event cursor for SERVICE."
  (control-host-current-cursor (%service-host service)))

(defun application-service-follow (service &key after (limit nil))
  "Subscribe to control events after the current cursor for SERVICE."
  (%with-service-control-errors
    (control-host-follow (%service-host service)
                         :after after
                         :limit (or limit 64))))

(defun application-service-subscribe (service &key after (limit nil))
  "Subscribe to control events from SERVICE."
  (%with-service-control-errors
    (control-host-subscribe (%service-host service)
                            :after after
                            :limit (or limit 64))))

(defun application-service-subscription-poll (subscription &key (limit nil))
  "Poll control SUBSCRIPTION for new events."
  (%with-service-control-errors
    (control-subscription-poll subscription :limit limit)))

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
  (%with-service-control-errors
    (control-host-dispatch (%service-host service) request)))

(defun application-service-request (service method &key params token)
  "Send a control request METHOD to SERVICE."
  (%with-service-control-errors
    (control-host-request (%service-host service) method :params params :token token)))

(defun application-service-call (service method &key params token)
  "Invoke control method METHOD on SERVICE and return the unwrapped result."
  (%with-service-control-errors
    (control-host-call (%service-host service) method :params params :token token)))

(defun application-service-result (response)
  "Return the payload of response from SERVICE."
  (%with-service-control-errors
    (control-host-result response)))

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
