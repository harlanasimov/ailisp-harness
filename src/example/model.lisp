(in-package #:ailh-example)

(defclass example-item ()
  ((id :initarg :id
       :reader example-item-id)
   (label :initarg :label
          :reader example-item-label)
   (tags :initarg :tags
         :initform nil
         :reader %example-item-tags))
  (:documentation "Immutable example item model; construct with MAKE-EXAMPLE-ITEM."))

(defun example-item-tags (item)
  "Return a fresh copy of ITEM's tag list."
  (check-type item example-item)
  (copy-list (%example-item-tags item)))
