(in-package #:lisp-harness.builtins)

(define-condition builtin-tool-error (tool-error)
  ((reason :initarg :reason
           :reader builtin-tool-error-reason))
  (:report (lambda (condition stream)
             (format stream "Built-in tool error: ~A"
                     (builtin-tool-error-reason condition))))
  (:documentation "Signaled for operational errors in built-in tool handlers."))
