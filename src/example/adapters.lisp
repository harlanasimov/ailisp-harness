(in-package #:ailh-example)

(defclass function-example-adapter (example-adapter)
  ((id :initarg :id
       :reader %function-example-adapter-id)
   (function :initarg :function
             :reader %function-example-adapter-function))
  (:documentation "Concrete adapter delegating EXAMPLE-ITEM-RENDER to an injected function."))

(defun make-function-example-adapter (&key id function)
  "Create a function-backed EXAMPLE-ADAPTER with ID and FUNCTION."
  (unless (and id (symbolp id))
    (error 'example-error
           :reason "Function example adapter id must be a non-nil symbol."))
  (unless (functionp function)
    (error 'example-error
           :reason "Function example adapter requires a function."))
  (make-instance 'function-example-adapter
                 :id id
                 :function function))

(defmethod example-adapter-id ((adapter function-example-adapter))
  (%function-example-adapter-id adapter))

(defmethod example-item-render ((adapter function-example-adapter) item)
  (validate-example-item item)
  (funcall (%function-example-adapter-function adapter) item))

(defun %format-example-item (item &optional prefix)
  (let ((tags (example-item-tags item)))
    (format nil "~@[~A:~]~(~A~)/~A~@[ [~{~A~^,~}]~]"
            prefix
            (example-item-id item)
            (example-item-label item)
            tags)))

(defun make-default-example-adapter ()
  "Create the default EXAMPLE-ADAPTER rendering `ID/LABEL [tags]`."
  (make-function-example-adapter
   :id :default
   :function (lambda (item)
               (%format-example-item item))))
