(in-package #:lisp-harness.protocols)

(define-condition protocol-error (harness-error)
  ((reason :initarg :reason
           :reader protocol-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (protocol-error-reason condition))))
  (:documentation "Base condition for external protocol adapters."))

(define-condition protocol-adapter-error (protocol-error)
  ()
  (:documentation "Signaled when a protocol adapter cannot be constructed or configured."))

(defun protocol-adapter-error-reason (condition)
  "Return CONDITION's adapter failure reason."
  (check-type condition protocol-adapter-error)
  (protocol-error-reason condition))

(define-condition protocol-control-error (protocol-error)
  ((method :initarg :method
           :reader protocol-control-error-method)
   (control-code :initarg :control-code
                 :reader protocol-control-error-code)
   (control-message :initarg :control-message
                    :reader protocol-control-error-message)
   (details :initarg :details :initform nil
            :reader protocol-control-error-details))
  (:report (lambda (condition stream)
             (format stream "Control method ~A failed (~A): ~A"
                     (protocol-control-error-method condition)
                     (protocol-control-error-code condition)
                     (protocol-control-error-message condition))))
  (:documentation "A control protocol error envelope surfaced by an adapter."))
