(in-package #:ailh-example)

(defun validate-example-item (item)
  "Validate ITEM and signal INVALID-EXAMPLE-ITEM on any boundary violation."
  (check-type item example-item)
  (unless (and (symbolp (example-item-id item))
               (not (null (example-item-id item))))
    (error 'invalid-example-item
           :reason "Example item id must be a non-nil symbol."))
  (unless (and (stringp (example-item-label item))
               (plusp (length (example-item-label item))))
    (error 'invalid-example-item
           :reason "Example item label must be a non-empty string."))
  (let ((tags (%example-item-tags item)))
    (unless (and (listp tags)
                 (every (lambda (tag)
                          (and (stringp tag)
                               (plusp (length tag))))
                        tags))
      (error 'invalid-example-item
             :reason "Example item tags must be a list of non-empty strings.")))
  item)

(defun make-example-item (&key id label tags)
  "Construct and validate an EXAMPLE-ITEM."
  (validate-example-item
   (make-instance 'example-item
                  :id id
                  :label label
                  :tags (copy-list tags))))
