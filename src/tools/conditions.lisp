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
