(in-package #:lisp-harness.llm)

(defgeneric provider-id (provider)
  (:documentation "Return the unique, non-nil symbol identifier of PROVIDER."))

(defgeneric provider-complete (provider request)
  (:documentation "Return a <COMPLETION-RESPONSE> for REQUEST.

Implementations must treat REQUEST as immutable and must not rely on global
state. Provider-specific failures should signal a PROVIDER-ERROR condition."))

(defgeneric provider-stream (provider request)
  (:documentation "Return an <LLM-STREAM> producing stream events for REQUEST.

Implementations may perform setup work (for example opening a connection) before
returning the stream. Stream iteration failures should signal a PROVIDER-ERROR."))

(defgeneric llm-stream-next (stream)
  (:documentation "Return the next <STREAM-EVENT> from STREAM, or NIL when exhausted."))

(defgeneric llm-stream-close (stream)
  (:documentation "Close STREAM and release resources. Return NIL."))

(defgeneric llm-stream-cancel (stream)
  (:documentation "Cooperatively cancel STREAM, unblock pending reads, and close it.

Providers may override this for immediate transport cancellation; the default
method delegates to LLM-STREAM-CLOSE."))

(defgeneric provider-stream-v2 (provider request)
  (:documentation "Return a v2 <LLM-STREAM> for REQUEST.

The default method wraps PROVIDER-STREAM with an adapter that preserves native
v2 events and upgrades legacy text/finish streams with block boundaries and
usage metadata. Implementations must remain single-attempt; durable retry
scheduling belongs to the caller/agent runtime."))

(defgeneric llm-cancellation-requested-p (token)
  (:documentation "Return true when TOKEN requests cooperative stream cancellation.

NIL means not cancelled; a function token is called with no arguments. Agent
cancellation tokens specialize this generic in the agent system."))

(defgeneric retryable-error-p (condition)
  (:documentation "Return true when CONDITION represents a retryable provider failure."))
