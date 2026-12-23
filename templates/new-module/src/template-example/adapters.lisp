(in-package #:ailh-template-example)

(defclass function-template-adapter (template-adapter)
  ((id :initarg :id
       :reader %function-template-adapter-id)
   (function :initarg :function
             :reader %function-template-adapter-function))
  (:documentation "Concrete adapter delegating TEMPLATE-ITEM-EXECUTE to an injected function."))

(defun make-function-template-adapter (&key id function)
  "Create a function-backed TEMPLATE-ADAPTER with ID and FUNCTION."
  (unless (and id (symbolp id))
    (error 'template-error
           :reason "Function template adapter id must be a non-nil symbol."))
  (unless (functionp function)
    (error 'template-error
           :reason "Function template adapter requires a function."))
  (make-instance 'function-template-adapter
                 :id id
                 :function function))

(defmethod template-adapter-id ((adapter function-template-adapter))
  (%function-template-adapter-id adapter))

(defmethod template-item-execute ((adapter function-template-adapter) item)
  (validate-template-item item)
  (funcall (%function-template-adapter-function adapter) item))
