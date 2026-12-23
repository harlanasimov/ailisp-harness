(in-package #:ailh-execution-core)

;;; Remote execution channel boundary

(defclass remote-execution-channel ()
  ((id :initarg :id
       :initform :remote-channel
       :reader remote-channel-id))
  (:documentation "Abstract authenticated transport channel to remote workers."))

(defgeneric remote-channel-available-p (channel worker)
  (:documentation "Return true when CHANNEL can reach WORKER."))

(defmethod remote-channel-available-p ((channel remote-execution-channel) worker)
  (declare (ignore channel worker))
  t)

(defgeneric remote-channel-submit (channel message)
  (:documentation "Submit MESSAGE and return the worker response message or plist."))

(defmethod remote-channel-submit ((channel remote-execution-channel) message)
  (declare (ignore message))
  (%remote-protocol-error
   (format nil "Remote channel ~S does not implement submit." (remote-channel-id channel))))

(defgeneric remote-channel-status (channel message)
  (:documentation "Request execution status using MESSAGE."))

(defmethod remote-channel-status ((channel remote-execution-channel) message)
  (declare (ignore channel message))
  nil)

(defgeneric remote-channel-cancel (channel message)
  (:documentation "Request cancellation using MESSAGE."))

(defmethod remote-channel-cancel ((channel remote-execution-channel) message)
  (declare (ignore channel message))
  nil)

(defgeneric remote-channel-terminate (channel message)
  (:documentation "Request termination using MESSAGE."))

(defmethod remote-channel-terminate ((channel remote-execution-channel) message)
  (declare (ignore channel message))
  nil)

(defclass function-remote-channel (remote-execution-channel)
  ((availability-function :initarg :availability-function
                          :initform nil
                          :reader %function-remote-channel-availability)
   (submit-function :initarg :submit-function
                    :reader %function-remote-channel-submit)
   (status-function :initarg :status-function
                    :initform nil
                    :reader %function-remote-channel-status)
   (cancel-function :initarg :cancel-function
                    :initform nil
                    :reader %function-remote-channel-cancel)
   (terminate-function :initarg :terminate-function
                       :initform nil
                       :reader %function-remote-channel-terminate))
  (:documentation "Function-injected remote execution channel adapter for tests."))

(defun make-function-remote-channel (&key (id :function-remote-channel)
                                         availability-function submit-function
                                         status-function cancel-function
                                         terminate-function)
  "Create a function-backed remote channel.

Hooks: SUBMIT-FUNCTION `(lambda (channel message))`, STATUS/CANCEL/TERMINATE
`(lambda (channel message))`, AVAILABILITY-FUNCTION `(lambda (channel worker))`."
  (unless (functionp submit-function)
    (%remote-protocol-error "Remote channel submit-function is required."))
  (dolist (pair (list (cons "availability" availability-function)
                      (cons "status" status-function)
                      (cons "cancel" cancel-function)
                      (cons "terminate" terminate-function)))
    (let ((value (cdr pair)))
      (unless (or (null value) (functionp value))
        (%remote-protocol-error
         (format nil "Remote channel ~A hook must be NIL or a function." (car pair))))))
  (make-instance 'function-remote-channel
                 :id id
                 :availability-function availability-function
                 :submit-function submit-function
                 :status-function status-function
                 :cancel-function cancel-function
                 :terminate-function terminate-function))

(defmethod remote-channel-available-p ((channel function-remote-channel) worker)
  (let ((hook (%function-remote-channel-availability channel)))
    (if hook (and (funcall hook channel worker) t) t)))

(defmethod remote-channel-submit ((channel function-remote-channel) message)
  (funcall (%function-remote-channel-submit channel) channel message))

(defmethod remote-channel-status ((channel function-remote-channel) message)
  (let ((hook (%function-remote-channel-status channel)))
    (and hook (funcall hook channel message))))

(defmethod remote-channel-cancel ((channel function-remote-channel) message)
  (let ((hook (%function-remote-channel-cancel channel)))
    (and hook (funcall hook channel message))))

(defmethod remote-channel-terminate ((channel function-remote-channel) message)
  (let ((hook (%function-remote-channel-terminate channel)))
    (and hook (funcall hook channel message))))
