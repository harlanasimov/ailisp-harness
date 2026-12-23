(in-package #:ailh-template-example)

(defclass template-item ()
  ((id :initarg :id
       :reader template-item-id)
   (name :initarg :name
         :reader template-item-name)
   (status :initarg :status
           :initform :ready
           :reader template-item-status)
   (metadata :initarg :metadata
             :initform nil
             :reader %template-item-metadata))
  (:documentation "Immutable template item model; construct with MAKE-TEMPLATE-ITEM."))

(defun template-item-metadata (item)
  "Return a fresh copy of ITEM's metadata plist."
  (check-type item template-item)
  (copy-tree (%template-item-metadata item)))
