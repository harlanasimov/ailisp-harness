(in-package #:ailh-template-example)

(defclass template-adapter ()
  ()
  (:documentation "Abstract adapter boundary; concrete adapters implement TEMPLATE-ITEM-EXECUTE."))

(defgeneric template-adapter-id (adapter)
  (:documentation "Return the unique identifier for ADAPTER."))

(defgeneric template-item-execute (adapter item)
  (:documentation "Execute ITEM through ADAPTER and return the adapted result."))
