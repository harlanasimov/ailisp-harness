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
   ;; Permissions
   #:<tool-permission>
   #:make-tool-permission
   #:tool-permission-tool-id
   #:tool-permission-filesystem-read-roots
   #:tool-permission-filesystem-write-roots
   #:tool-permission-process-executables
   #:tool-permission-process-working-directories
   #:tool-permission-risk-level
   #:tool-permission-requires-approval-p
   ;; Approval hooks
   #:<approval-request>
   #:make-approval-request
   #:approval-request-tool-call
   #:approval-request-definition
   #:approval-request-permission
   #:approval-request-arguments
   #:approval-request-execution-context
   #:<approval-hook>
   #:request-tool-approval
   #:<function-approval-hook>
   #:make-function-approval-hook
   #:function-approval-hook-function
   #:<allow-all-approver>
   #:<deny-all-approver>
   ;; Execution
   #:<tool-execution-context>
   #:make-tool-execution-context
   #:tool-execution-context-context
   #:tool-execution-context-definition
   #:tool-execution-context-permission
   #:tool-execution-context-observer
   #:<tool-executor>
   #:make-tool-executor
   #:tool-executor-register
   #:tool-executor-unregister
   #:tool-executor-find
   #:tool-executor-ids
   #:tool-executor-register-permission
   #:tool-executor-find-permission
   #:tool-executor-remove-permission
   #:tool-executor-permissions
   #:tool-executor-approval-hook
   #:tool-executor-set-approval-hook
   #:execute-tool-call
   ;; Filesystem and process boundaries
   #:authorize-tool-path
   #:read-tool-file
   #:write-tool-file
   #:<tool-process-result>
   #:tool-process-result-exit-code
   #:tool-process-result-stdout
   #:tool-process-result-stderr
   #:run-tool-process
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
   #:unknown-tool-handler-id
   #:invalid-tool-permission
   #:invalid-tool-permission-reason
   #:duplicate-tool-permission
   #:duplicate-tool-permission-id
   #:invalid-tool-approval-hook
   #:invalid-tool-approval-hook-reason
   #:tool-approval-denied
   #:tool-approval-denied-tool-id
   #:tool-approval-denied-reason
   #:tool-permission-denied
   #:tool-permission-denied-tool-id
   #:tool-permission-denied-operation
   #:tool-permission-denied-target
   #:tool-permission-denied-reason
   #:tool-process-error
   #:tool-process-error-tool-id
   #:tool-process-error-reason))
