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

(defgeneric retryable-error-p (condition)
  (:documentation "Return true when CONDITION represents a retryable provider failure."))
