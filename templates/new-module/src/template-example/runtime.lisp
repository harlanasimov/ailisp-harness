(in-package #:ailh-template-example)

(defclass template-runtime ()
  ((adapters :initform (make-hash-table :test #'equal)
             :reader %template-runtime-adapters))
  (:documentation "Explicit runtime composition/registry injected by callers."))

(defun make-template-runtime ()
  "Create an empty TEMPLATE-RUNTIME."
  (make-instance 'template-runtime))

(defun template-runtime-register (runtime adapter)
  "Register ADAPTER in RUNTIME under its TEMPLATE-ADAPTER-ID."
  (check-type runtime template-runtime)
  (check-type adapter template-adapter)
  (setf (gethash (template-adapter-id adapter)
                 (%template-runtime-adapters runtime))
        adapter)
  adapter)

(defun template-runtime-find (runtime adapter-id)
  "Return the adapter registered under ADAPTER-ID in RUNTIME, or NIL."
  (check-type runtime template-runtime)
  (gethash adapter-id (%template-runtime-adapters runtime)))

(defun template-runtime-execute (runtime adapter-id item)
  "Validate ITEM and execute it through RUNTIME's ADAPTER-ID."
  (let ((adapter (template-runtime-find runtime adapter-id)))
    (unless adapter
      (error 'template-error
             :reason (format nil "Unknown template adapter ~S." adapter-id)))
    (validate-template-item item)
    (template-item-execute adapter item)))
