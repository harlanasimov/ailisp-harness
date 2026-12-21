(in-package #:lisp-harness.tools)

(define-condition tool-error (harness-error)
  ()
  (:documentation "Base condition for tool definition, registry, and execution errors."))

(define-condition invalid-tool-call (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-call-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool call: ~A"
                     (invalid-tool-call-reason condition))))
  (:documentation "Signaled when a tool call has an invalid id, name, or arguments."))

(define-condition invalid-tool-parameter (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-parameter-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool parameter: ~A"
                     (invalid-tool-parameter-reason condition))))
  (:documentation "Signaled when a tool parameter declaration is invalid."))

(define-condition invalid-tool-definition (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-definition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool definition: ~A"
                     (invalid-tool-definition-reason condition))))
  (:documentation "Signaled when a tool definition is malformed."))

(define-condition invalid-tool-arguments (tool-error)
  ((tool-id :initarg :tool-id
            :reader invalid-tool-arguments-tool-id)
   (arguments :initarg :arguments
              :reader invalid-tool-arguments-arguments)
   (reason :initarg :reason
           :reader invalid-tool-arguments-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid arguments ~S for tool ~S: ~A"
                     (invalid-tool-arguments-arguments condition)
                     (invalid-tool-arguments-tool-id condition)
                     (invalid-tool-arguments-reason condition))))
  (:documentation "Signaled when tool call arguments fail schema validation."))

(define-condition invalid-tool-handler (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader invalid-tool-handler-tool-id)
   (reason :initarg :reason
           :reader invalid-tool-handler-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool handler~@[ for ~S~]: ~A"
                     (invalid-tool-handler-tool-id condition)
                     (invalid-tool-handler-reason condition))))
  (:documentation "Signaled when registering a malformed or non-callable handler."))

(define-condition duplicate-tool (tool-error)
  ((tool-id :initarg :tool-id
            :reader duplicate-tool-id))
  (:report (lambda (condition stream)
             (format stream "A tool definition with id ~S is already registered."
                     (duplicate-tool-id condition))))
  (:documentation "Signaled when registering a tool definition whose id already exists."))

(define-condition unknown-tool (tool-error)
  ((tool-id :initarg :tool-id
            :reader unknown-tool-id))
  (:report (lambda (condition stream)
             (format stream "No tool definition with id ~S is registered."
                     (unknown-tool-id condition))))
  (:documentation "Signaled when a tool id is not present in a registry or executor."))

(define-condition duplicate-tool-handler (tool-error)
  ((tool-id :initarg :tool-id
            :reader duplicate-tool-handler-id))
  (:report (lambda (condition stream)
             (format stream "A handler for tool ~S is already registered."
                     (duplicate-tool-handler-id condition))))
  (:documentation "Signaled when registering a handler for an already-handled tool id."))

(define-condition unknown-tool-handler (tool-error)
  ((tool-id :initarg :tool-id
            :reader unknown-tool-handler-id))
  (:report (lambda (condition stream)
             (format stream "No handler is registered for tool ~S."
                     (unknown-tool-handler-id condition))))
  (:documentation "Signaled when executing a tool that has no registered handler."))

(define-condition invalid-tool-permission (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-permission-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool permission: ~A"
                     (invalid-tool-permission-reason condition))))
  (:documentation "Signaled when a tool permission declaration is malformed."))

(define-condition duplicate-tool-permission (tool-error)
  ((tool-id :initarg :tool-id
            :reader duplicate-tool-permission-id))
  (:report (lambda (condition stream)
             (format stream "A permission declaration for tool ~S is already registered."
                     (duplicate-tool-permission-id condition))))
  (:documentation "Signaled when registering a permission for an already-permissioned tool."))

(define-condition invalid-tool-approval-hook (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-approval-hook-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool approval hook: ~A"
                     (invalid-tool-approval-hook-reason condition))))
  (:documentation "Signaled when an approval hook is not callable."))

(define-condition invalid-tool-question-hook (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-question-hook-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool question hook: ~A"
                     (invalid-tool-question-hook-reason condition))))
  (:documentation "Signaled when a question hook is not callable."))

(define-condition tool-question-error (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader tool-question-error-tool-id)
   (reason :initarg :reason
           :reader tool-question-error-reason))
  (:report (lambda (condition stream)
             (format stream "User question failed~@[ for tool ~S~]: ~A"
                     (tool-question-error-tool-id condition)
                     (tool-question-error-reason condition))))
  (:documentation "Signaled when a tool cannot obtain or complete a user question."))

(define-condition tool-approval-denied (tool-error)
  ((tool-id :initarg :tool-id
            :reader tool-approval-denied-tool-id)
   (reason :initarg :reason
           :reader tool-approval-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Approval denied for tool ~S: ~A"
                     (tool-approval-denied-tool-id condition)
                     (tool-approval-denied-reason condition))))
  (:documentation "Signaled when a high-risk tool call is not approved."))

(define-condition tool-permission-denied (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader tool-permission-denied-tool-id)
   (operation :initarg :operation
              :reader tool-permission-denied-operation)
   (target :initarg :target
           :initform nil
           :reader tool-permission-denied-target)
   (reason :initarg :reason
           :reader tool-permission-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Permission denied for tool ~S operation ~S~@[ on ~S~]: ~A"
                     (tool-permission-denied-tool-id condition)
                     (tool-permission-denied-operation condition)
                     (tool-permission-denied-target condition)
                     (tool-permission-denied-reason condition))))
  (:documentation "Signaled when a filesystem or process boundary is violated."))

(define-condition tool-process-error (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader tool-process-error-tool-id)
   (reason :initarg :reason
           :reader tool-process-error-reason))
  (:report (lambda (condition stream)
             (format stream "Tool process error~@[ for ~S~]: ~A"
                     (tool-process-error-tool-id condition)
                     (tool-process-error-reason condition))))
  (:documentation "Signaled when a permitted process request is malformed or fails to launch."))


(define-condition invalid-tool-output (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader invalid-tool-output-tool-id)
   (result :initarg :result
           :initform nil
           :reader invalid-tool-output-result)
   (reason :initarg :reason
           :reader invalid-tool-output-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid output for tool ~S: ~A"
                     (invalid-tool-output-tool-id condition)
                     (invalid-tool-output-reason condition))))
  (:documentation "Signaled when a tool result fails output schema or validator checks."))

(define-condition invalid-tool-pipeline (tool-error)
  ((reason :initarg :reason
           :reader invalid-tool-pipeline-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid tool execution pipeline: ~A"
                     (invalid-tool-pipeline-reason condition))))
  (:documentation "Signaled when pipeline hooks, guards, or configuration are invalid."))

(define-condition tool-guard-denied (tool-error)
  ((tool-id :initarg :tool-id
            :reader tool-guard-denied-tool-id)
   (guard :initarg :guard
          :initform nil
          :reader tool-guard-denied-guard)
   (reason :initarg :reason
           :reader tool-guard-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Guard ~S denied tool ~S: ~A"
                     (tool-guard-denied-guard condition)
                     (tool-guard-denied-tool-id condition)
                     (tool-guard-denied-reason condition))))
  (:documentation "Signaled when a monotonic deny-only pipeline guard rejects a call."))

(define-condition tool-timeout-error (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader tool-timeout-error-tool-id)
   (timeout :initarg :timeout
            :initform nil
            :reader tool-timeout-error-timeout)
   (reason :initarg :reason
           :reader tool-timeout-error-reason))
  (:report (lambda (condition stream)
             (format stream "Tool ~S timed out~@[ after ~,3Fs~]: ~A"
                     (tool-timeout-error-tool-id condition)
                     (tool-timeout-error-timeout condition)
                     (tool-timeout-error-reason condition))))
  (:documentation "Signaled when a tool handler exceeds its execution timeout."))

(define-condition tool-execution-cancelled (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader tool-execution-cancelled-tool-id)
   (reason :initarg :reason
           :reader tool-execution-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Tool ~S execution cancelled: ~A"
                     (tool-execution-cancelled-tool-id condition)
                     (tool-execution-cancelled-reason condition))))
  (:documentation "Signaled when cooperative cancellation stops a tool execution."))

(define-condition tool-outcome-unknown (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader tool-outcome-unknown-tool-id)
   (cause :initarg :cause
          :initform nil
          :reader tool-outcome-unknown-cause)
   (reason :initarg :reason
           :reader tool-outcome-unknown-reason))
  (:report (lambda (condition stream)
             (format stream "Tool ~S side-effect outcome cannot be proven: ~A"
                     (tool-outcome-unknown-tool-id condition)
                     (tool-outcome-unknown-reason condition))))
  (:documentation "Signaled when a side-effecting handler fails after invocation, making its side-effect status unprovable."))

(define-condition invalid-sandbox-policy (tool-error)
  ((reason :initarg :reason
           :reader invalid-sandbox-policy-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid sandbox policy: ~A"
                     (invalid-sandbox-policy-reason condition))))
  (:documentation "Signaled when a sandbox policy is malformed."))

(define-condition invalid-sandbox-backend (tool-error)
  ((reason :initarg :reason
           :reader invalid-sandbox-backend-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid sandbox backend: ~A"
                     (invalid-sandbox-backend-reason condition))))
  (:documentation "Signaled when a sandbox backend is malformed or misconfigured."))

(define-condition sandbox-unavailable (tool-error)
  ((backend-name :initarg :backend-name
                 :initform nil
                 :reader sandbox-unavailable-backend-name)
   (reason :initarg :reason
           :reader sandbox-unavailable-reason))
  (:report (lambda (condition stream)
             (format stream "Sandbox backend ~S is unavailable: ~A"
                     (sandbox-unavailable-backend-name condition)
                     (sandbox-unavailable-reason condition))))
  (:documentation "Signaled fail-closed when a required sandbox backend cannot enforce policy."))

(define-condition sandbox-denied (tool-error)
  ((tool-id :initarg :tool-id
            :initform nil
            :reader sandbox-denied-tool-id)
   (operation :initarg :operation
              :reader sandbox-denied-operation)
   (target :initarg :target
           :initform nil
           :reader sandbox-denied-target)
   (mode :initarg :mode
         :initform nil
         :reader sandbox-denied-mode)
   (reason :initarg :reason
           :reader sandbox-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Sandbox denied tool ~S operation ~S~@[ on ~S~] under mode ~S: ~A"
                     (sandbox-denied-tool-id condition)
                     (sandbox-denied-operation condition)
                     (sandbox-denied-target condition)
                     (sandbox-denied-mode condition)
                     (sandbox-denied-reason condition))))
  (:documentation "Signaled when a sandbox policy forbids a required capability."))
