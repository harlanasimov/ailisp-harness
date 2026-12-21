(defpackage #:lisp-harness.tools
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<context>)
  (:documentation "Tool calls, tool definitions, definition registry, and executor.

Tool definitions are descriptive metadata registered in a <TOOL-REGISTRY>.
Execution is handled separately by a <TOOL-EXECUTOR> behind EXECUTE-TOOL-CALL,
allowing policy, approval, and sandbox layers to be added without changing
tool definitions.")
  (:export
   ;; Tool calls
   #:<tool-call>
   #:make-tool-call
   #:tool-call-id
   #:tool-call-name
   #:tool-call-arguments
   ;; Parameters and definitions
   #:<tool-parameter>
   #:make-tool-parameter
   #:tool-parameter-name
   #:tool-parameter-type
   #:tool-parameter-description
   #:tool-parameter-required-p
   #:tool-parameter-default
   #:tool-parameter-default-supplied-p
   #:<tool-definition>
   #:make-tool-definition
   #:tool-definition-id
   #:tool-definition-description
   #:tool-definition-parameters
   #:tool-definition-find-parameter
   #:validate-tool-arguments
   ;; Definition registry
   #:<tool-registry>
   #:make-tool-registry
   #:tool-registry-register
   #:tool-registry-find
   #:tool-registry-remove
   #:tool-registry-definitions
   #:tool-registry-ids
   ;; Execution
   #:<tool-execution-context>
   #:make-tool-execution-context
   #:tool-execution-context-context
   #:tool-execution-context-definition
   #:<tool-executor>
   #:make-tool-executor
   #:tool-executor-register
   #:tool-executor-unregister
   #:tool-executor-find
   #:tool-executor-ids
   #:execute-tool-call
   ;; Conditions
   #:tool-error
   #:invalid-tool-call
   #:invalid-tool-call-reason
   #:invalid-tool-parameter
   #:invalid-tool-parameter-reason
   #:invalid-tool-definition
   #:invalid-tool-definition-reason
   #:invalid-tool-arguments
   #:invalid-tool-arguments-tool-id
   #:invalid-tool-arguments-arguments
   #:invalid-tool-arguments-reason
   #:invalid-tool-handler
   #:invalid-tool-handler-tool-id
   #:invalid-tool-handler-reason
   #:duplicate-tool
   #:duplicate-tool-id
   #:unknown-tool
   #:unknown-tool-id
   #:duplicate-tool-handler
   #:duplicate-tool-handler-id
   #:unknown-tool-handler
   #:unknown-tool-handler-id))
