(in-package #:lisp-harness.agent)

(defclass <agent-context-controller> ()
  ()
  (:documentation "Base protocol object for context governance integrated into the agent loop.

Context systems subclass this controller and specialize AGENT-CONTEXT-* generic
functions to compact logs before requests, recover from context overflow, record
provider token anchors, and spill oversized tool outputs without making the agent
runtime depend on a concrete context implementation."))

(defgeneric agent-context-prepare-request (controller state request)
  (:documentation "Prepare or replace REQUEST before it is logged and sent.

Must return a <COMPLETION-REQUEST>. The default method returns REQUEST
unchanged."))

(defgeneric agent-context-recover-request (controller state request condition
                                           &key attempt)
  (:documentation "Attempt context recovery after a model attempt failed with CONDITION.

Return NIL to leave normal retry/error handling in place, or a replacement
<COMPLETION-REQUEST> to retry immediately after logging a zero-delay retry
event."))

(defgeneric agent-context-observe-response (controller state request response)
  (:documentation "Observe a successful RESPONSE to REQUEST for token calibration."))

(defgeneric agent-context-report (controller agent &key request)
  (:documentation "Return a safe report plist describing context usage, pressure,
compaction policy/state, and usage anchors for AGENT, or NIL when unsupported.

The optional REQUEST may be supplied by callers that already built one; otherwise
the controller estimates from AGENT's current conversation and tool registry."))

(defgeneric agent-compact-context (controller agent &key reason)
  (:documentation "Request an explicit context compaction for AGENT.

Returns NIL when the controller does not support on-demand compaction, or a
compaction summary plist when compaction was attempted."))

(defgeneric agent-context-project-tool-output (controller state tool-call-id
                                               tool-name observation)
  (:documentation "Project a tool OBSERVATION before it is logged.

Returns a plist with :OBSERVATION (the string to log) and :ARTIFACT (NIL or a
proper plist with :ID, :KIND, :LOCATOR, :MEDIA-TYPE, :SIZE, :DIGEST, and
optional :METADATA) that the agent records as a following <ARTIFACT-EVENT>."))

(defmethod agent-context-prepare-request ((controller <agent-context-controller>)
                                          state request)
  (declare (ignore controller state))
  request)

(defmethod agent-context-recover-request ((controller <agent-context-controller>)
                                          state request condition &key attempt)
  (declare (ignore controller state request condition attempt))
  nil)

(defmethod agent-context-observe-response ((controller <agent-context-controller>)
                                           state request response)
  (declare (ignore controller state request response))
  nil)

(defmethod agent-context-report ((controller <agent-context-controller>) agent &key request)
  (declare (ignore controller agent request))
  nil)

(defmethod agent-compact-context ((controller <agent-context-controller>) agent &key reason)
  (declare (ignore controller agent reason))
  nil)

(defmethod agent-context-project-tool-output ((controller <agent-context-controller>)
                                              state tool-call-id tool-name observation)
  (declare (ignore controller state tool-call-id tool-name))
  (list :observation observation :artifact nil))
