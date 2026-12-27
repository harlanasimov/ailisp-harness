(in-package #:ailh-example)

(defclass example-adapter ()
  ()
  (:documentation "Abstract adapter boundary; concrete adapters implement EXAMPLE-ITEM-RENDER."))

(defgeneric example-adapter-id (adapter)
  (:documentation "Return the unique identifier for ADAPTER."))

(defgeneric example-item-render (adapter item)
  (:documentation "Render ITEM through ADAPTER and return the rendered string."))
