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
