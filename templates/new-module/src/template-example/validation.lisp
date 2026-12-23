(in-package #:ailh-template-example)

(defun template-item-status-p (status)
  (member status '(:ready :running :done :failed) :test #'eq))

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (evenp (length value))
         (error () nil))))

(defun validate-template-item (item)
  "Validate ITEM and signal INVALID-TEMPLATE-ITEM on any boundary violation."
  (check-type item template-item)
  (unless (and (stringp (template-item-id item))
               (plusp (length (template-item-id item))))
    (error 'invalid-template-item
           :reason "Template item id must be a non-empty string."))
  (unless (and (stringp (template-item-name item))
               (plusp (length (template-item-name item))))
    (error 'invalid-template-item
           :reason "Template item name must be a non-empty string."))
  (unless (template-item-status-p (template-item-status item))
    (error 'invalid-template-item
           :reason "Template item status must be one of :READY, :RUNNING, :DONE, or :FAILED."))
  (unless (or (null (template-item-metadata item))
              (%proper-plist-p (template-item-metadata item)))
    (error 'invalid-template-item
           :reason "Template item metadata must be NIL or a proper plist."))
  item)

(defun make-template-item (&key id name (status :ready) metadata)
  "Construct and validate a TEMPLATE-ITEM."
  (validate-template-item
   (make-instance 'template-item
                  :id id
                  :name name
                  :status status
                  :metadata (copy-tree metadata))))
