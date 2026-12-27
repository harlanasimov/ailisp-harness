(in-package #:ailh-agent-protocol)

;;; Context hook protocol

(defclass context-controller ()
  ()
  (:documentation "Provider- and persistence-independent context governance hook.

Context systems subclass this controller and specialize AGENT-CONTEXT-*
generic functions to compact logs before requests, recover from context
overflow, record provider token anchors, and spill oversized tool outputs
without making the agent runtime depend on a concrete context implementation."))

(defgeneric context-controller-for-run (controller run &key model budget context)
  (:documentation "Return a CONTEXT-CONTROLLER configured for one agent RUN.

MODEL is the agent model string and BUDGET is the effective context budget.
RUN may be a canonical Run or NIL for legacy per-agent configuration.
Controllers that are stateless or shared may return themselves."))

(defmethod context-controller-for-run ((controller context-controller)
                                       run &key model budget context)
  (declare (ignore run model budget context))
  controller)

(defgeneric agent-context-prepare-request (controller state request)
  (:documentation "Prepare or replace REQUEST before it is logged and sent.

Must return a COMPLETION-REQUEST. The default method returns REQUEST
unchanged."))

(defgeneric agent-context-recover-request (controller state request condition
                                           &key attempt)
  (:documentation "Attempt context recovery after a model attempt failed with CONDITION.

Return NIL to leave normal retry/error handling in place, or a replacement
COMPLETION-REQUEST to retry immediately after logging a zero-delay retry
event."))

(defgeneric agent-context-observe-response (controller state request response
                                            &optional context)
  (:documentation "Observe a successful RESPONSE to REQUEST for token calibration."))

(defgeneric agent-context-report (controller agent &key request context)
  (:documentation "Return a safe report plist describing context usage, pressure,
compaction policy/state, and usage anchors for AGENT, or NIL when unsupported.

The optional REQUEST may be supplied by callers that already built one; otherwise
the controller estimates from AGENT's current runtime state."))

(defgeneric agent-compact-context (controller agent &key reason)
  (:documentation "Request an explicit context compaction for AGENT.

Returns NIL when the controller does not support on-demand compaction, or a
compaction summary plist when compaction was attempted."))

(defgeneric agent-context-project-tool-output (controller state tool-call-id
                                               tool-name observation)
  (:documentation "Project a tool OBSERVATION before it is logged.

Returns a plist with :OBSERVATION (the string to log) and :ARTIFACT (NIL or a
proper plist with :ID, :KIND, :LOCATOR, :MEDIA-TYPE, :SIZE, :DIGEST, and
optional :METADATA) that the agent records as a following ARTIFACT-EVENT."))

(defmethod agent-context-prepare-request ((controller context-controller)
                                          state request)
  (declare (ignore controller state))
  request)

(defmethod agent-context-recover-request ((controller context-controller)
                                          state request condition &key attempt)
  (declare (ignore controller state request condition attempt))
  nil)

(defmethod agent-context-observe-response ((controller context-controller)
                                           state request response
                                           &optional context)
  (declare (ignore controller state request response context))
  nil)

(defmethod agent-context-report ((controller context-controller) agent
                                 &key request context)
  (declare (ignore controller agent request context))
  nil)

(defmethod agent-compact-context ((controller context-controller) agent &key reason)
  (declare (ignore controller agent reason))
  nil)

(defmethod agent-context-project-tool-output ((controller context-controller)
                                              state tool-call-id tool-name observation)
  (declare (ignore controller state tool-call-id tool-name))
  (list :observation observation :artifact nil))
