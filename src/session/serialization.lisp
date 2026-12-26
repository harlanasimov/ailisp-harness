(in-package #:ailh-session)

(defun %invalid-data (reason)
  (error 'invalid-session-data :reason reason))

(defun %data-plist-p (form)
  (and (%proper-list-p form) (evenp (length form))))

(defun %require-tag (form expected form-name)
  (unless (and (%proper-list-p form) (not (null form)) (eq (first form) expected))
    (%invalid-data
     (format nil "Expected a ~S form for ~A, got ~S." expected form-name form)))
  (let ((plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-data
       (format nil "~A body must be a property list, got ~S." form-name plist)))
    plist))
