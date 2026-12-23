(in-package #:ailh-tools)

(defclass approval-request ()
  ((tool-call :initarg :tool-call
              :reader approval-request-tool-call)
   (definition :initarg :definition
               :initform nil
               :reader approval-request-definition)
   (permission :initarg :permission
               :reader approval-request-permission)
   (arguments :initarg :arguments
              :initform nil
              :reader approval-request-arguments)
   (execution-context :initarg :execution-context
                      :initform nil
                      :reader approval-request-execution-context)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :reader approval-request-correlation-id))
  (:documentation "Context passed to an approval hook before a high-risk tool runs."))

(defun make-approval-request (&key tool-call definition permission arguments
                                   execution-context correlation-id)
  "Create and validate an APPROVAL-REQUEST."
  (check-type tool-call tool-call)
  (check-type permission tool-permission)
  (check-type definition (or null tool-definition))
  (check-type arguments list)
  (when (and correlation-id
             (not (and (stringp correlation-id)
                       (plusp (length correlation-id)))))
    (error 'invalid-tool-approval-hook
           :reason "Approval request correlation-id must be NIL or a non-empty string."))
  (make-instance 'approval-request
                 :tool-call tool-call
                 :definition definition
                 :permission permission
                 :arguments arguments
                 :execution-context execution-context
                 :correlation-id correlation-id))

(defclass approval-hook ()
  ()
  (:documentation "Base class for approval hooks consulted before high-risk tools execute."))

(defclass function-approval-hook (approval-hook)
  ((function :initarg :function
             :reader function-approval-hook-function))
  (:documentation "Approval hook that delegates to a function of one APPROVAL-REQUEST."))

(defun make-function-approval-hook (function)
  "Wrap FUNCTION as an APPROVAL-HOOK."
  (let ((handler (cond
                   ((functionp function) function)
                   ((and (symbolp function) (fboundp function))
                    (symbol-function function))
                   (t
                    (error 'invalid-tool-approval-hook
                           :reason (format nil "Approval hook must be a function or fbound symbol, got ~S."
                                           function))))))
    (make-instance 'function-approval-hook :function handler)))

(defmethod request-tool-approval ((hook function-approval-hook) request)
  (funcall (function-approval-hook-function hook) request))

(defclass allow-all-approver (approval-hook)
  ()
  (:documentation "Approval hook that approves every request."))

(defmethod request-tool-approval ((hook allow-all-approver) request)
  (declare (ignore hook request))
  t)

(defclass deny-all-approver (approval-hook)
  ()
  (:documentation "Approval hook that denies every request."))

(defmethod request-tool-approval ((hook deny-all-approver) request)
  (declare (ignore hook request))
  (values nil "Denied by the deny-all approver."))

(defun %normalize-approval-hook (hook)
  (cond
    ((null hook) nil)
    ((typep hook 'approval-hook) hook)
    (t (make-function-approval-hook hook))))
