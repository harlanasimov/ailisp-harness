(in-package #:ailh-agent-protocol)

;;; Lifecycle observations and run entry

(defgeneric agent-runtime-observe-lifecycle (runtime kind info &key state)
  (:documentation "Notify RUNTIME of lifecycle hook KIND with INFO.

Hook kinds include :PRE-STEP, :PREPARE-REQUEST, :REQUEST-ERROR,
:ASSISTANT-STREAM, :TOOL-EVENT, and :TURN-STOPPING. STATE may be supplied for
run-scoped hook overrides. Returns the hook result when meaningful, otherwise
NIL."))

(defgeneric agent-runtime-run (runtime &key max-turns hooks cancellation-token
                                              initial-turn)
  (:documentation "Execute RUNTIME's bounded run loop using the protocol hooks.

Returns a runtime-specific run result or signals a structured runtime condition."))
