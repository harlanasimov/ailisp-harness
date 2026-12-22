(in-package #:ailh-tests)

(defun make-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    context))
