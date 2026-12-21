(in-package #:lisp-harness.control)

(define-condition control-plane-error (harness-error)
  ()
  (:documentation "Base condition for control-plane registration and inspection errors."))

(define-condition invalid-control-id (control-plane-error)
  ((reason :initarg :reason
           :reader invalid-control-id-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid control id: ~A"
                     (invalid-control-id-reason condition))))
  (:documentation "Signaled when a control registry id is not a non-empty symbol or string."))

(define-condition duplicate-control-entry (control-plane-error)
  ((kind :initarg :kind
         :reader duplicate-control-entry-kind)
   (id :initarg :id
       :reader duplicate-control-entry-id))
  (:report (lambda (condition stream)
             (format stream "A control entry of kind ~S with id ~S is already registered."
                     (duplicate-control-entry-kind condition)
                     (duplicate-control-entry-id condition))))
  (:documentation "Signaled when registering an id already present for a control entry kind."))

(define-condition unknown-control-entry (control-plane-error)
  ((kind :initarg :kind
         :reader unknown-control-entry-kind)
   (id :initarg :id
       :initform nil
       :reader unknown-control-entry-id))
  (:report (lambda (condition stream)
             (format stream "No control entry of kind ~S with id ~S."
                     (unknown-control-entry-kind condition)
                     (unknown-control-entry-id condition))))
  (:documentation "Signaled when a requested kernel, agent, store, or session is not found."))

(define-condition control-plane-missing (control-plane-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No default control plane is installed.")))
  (:documentation "Signaled when a control command needs the default control plane and none is set."))
