(in-package #:lisp-harness.tools)

(defclass <tool-call> ()
  ((id :initarg :id
       :reader tool-call-id)
   (name :initarg :name
         :reader tool-call-name)
   (arguments :initarg :arguments
              :initform nil
              :reader tool-call-arguments))
  (:documentation "Model-requested invocation of a tool.

ID is a non-empty string used to correlate the invocation with its observation.
NAME is a non-nil symbol identifying the tool. ARGUMENTS is a property list
mapping non-nil symbol keys to values."))

(defmethod initialize-instance :after ((call <tool-call>) &key)
  (let ((id (tool-call-id call))
        (name (tool-call-name call))
        (arguments (tool-call-arguments call)))
    (unless (and (stringp id) (plusp (length id)))
      (error 'invalid-tool-call
             :reason (format nil "Tool call id must be a non-empty string, got ~S." id)))
    (unless (and name (symbolp name))
      (error 'invalid-tool-call
             :reason (format nil "Tool call name must be a non-nil symbol, got ~S." name)))
    (unless (and (listp arguments) (evenp (length arguments)))
      (error 'invalid-tool-call
             :reason (format nil "Tool call arguments must be a property list, got ~S."
                             arguments)))
    (loop for (key nil) on arguments by #'cddr
          do (unless (and key (symbolp key))
               (error 'invalid-tool-call
                      :reason (format nil "Tool call argument key ~S must be a non-nil symbol."
                                      key))))
    (setf (slot-value call 'arguments) (copy-list arguments))))

(defun make-tool-call (&key id name (arguments nil))
  "Create and validate a <TOOL-CALL>."
  (make-instance '<tool-call> :id id :name name :arguments arguments))
