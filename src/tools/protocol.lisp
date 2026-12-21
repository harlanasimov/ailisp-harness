(in-package #:lisp-harness.tools)

(defgeneric execute-tool-call (executor tool-call execution-context)
  (:documentation "Execute TOOL-CALL using EXECUTOR and EXECUTION-CONTEXT.

The default method validates arguments against the execution context's tool
definition (when present), enforces the registered tool permission and approval
hook when required, invokes the handler with the normalized argument plist and
EXECUTION-CONTEXT, and returns the handler's result."))

(defgeneric request-tool-approval (hook request)
  (:documentation "Ask HOOK to approve or reject an <APPROVAL-REQUEST>.

Return true to approve, or NIL (optionally with a reason string as a second
value) to deny."))
