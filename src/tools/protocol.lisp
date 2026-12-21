(in-package #:lisp-harness.tools)

(defgeneric execute-tool-call (executor tool-call execution-context)
  (:documentation "Execute TOOL-CALL using EXECUTOR and EXECUTION-CONTEXT.

The default method validates arguments against the execution context's tool
definition (when present), invokes the registered handler with the normalized
argument plist and EXECUTION-CONTEXT, and returns the handler's result."))
