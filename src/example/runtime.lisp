(in-package #:ailh-example)

(defclass example-runtime ()
  ((adapters :initform (make-hash-table :test #'eq)
             :reader %example-runtime-adapters))
  (:documentation "Explicit runtime composition/registry injected by callers."))

(defun make-example-runtime ()
  "Create an empty EXAMPLE-RUNTIME."
  (make-instance 'example-runtime))

(defun example-runtime-register (runtime adapter)
  "Register ADAPTER in RUNTIME under its EXAMPLE-ADAPTER-ID."
  (check-type runtime example-runtime)
  (check-type adapter example-adapter)
  (setf (gethash (example-adapter-id adapter)
                 (%example-runtime-adapters runtime))
        adapter)
  adapter)

(defun example-runtime-find (runtime adapter-id)
  "Return the adapter registered under ADAPTER-ID in RUNTIME, or NIL."
  (check-type runtime example-runtime)
  (gethash adapter-id (%example-runtime-adapters runtime)))

(defun example-runtime-render (runtime adapter-id item)
  "Validate ITEM and render it through RUNTIME's ADAPTER-ID."
  (check-type runtime example-runtime)
  (let ((adapter (example-runtime-find runtime adapter-id)))
    (unless adapter
      (error 'example-error
             :reason (format nil "Unknown example adapter ~S." adapter-id)))
    (validate-example-item item)
    (example-item-render adapter item)))
