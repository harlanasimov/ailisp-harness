(in-package #:ailh-observability)

;;; Shared validation and hook helpers for observability records and hooks

(defun %observability-non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %observability-identifier-p (value)
  (or (and value (symbolp value))
      (%observability-non-empty-string-p value)))

(defun %observability-proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %observability-plist-p (value)
  (and (%observability-proper-list-p value)
       (evenp (length value))
       (or (null value)
           (loop for (key nil) on value by #'cddr
                 always (keywordp key)))))

(defun %observability-safe-data-p (value &optional (depth 0))
  (and (<= depth 32)
       (cond
         ((null value) t)
         ((or (symbolp value) (stringp value) (characterp value) (realp value)) t)
         ((consp value)
          (let ((count 0)
                (current value))
            (loop while (consp current)
                  do (incf count)
                     (when (> count 1024)
                       (return-from %observability-safe-data-p nil))
                     (unless (%observability-safe-data-p (car current) (1+ depth))
                       (return-from %observability-safe-data-p nil))
                     (setf current (cdr current)))
            (null current)))
         (t nil))))

(defun %observability-copy-data (value)
  (cond
    ((consp value) (cons (%observability-copy-data (car value))
                         (%observability-copy-data (cdr value))))
    (t value)))

(defun %observability-validate-safe-plist (value description error-function)
  (unless (%observability-plist-p value)
    (funcall error-function
             (format nil "~A must be NIL or a property list, got ~S."
                     description value)))
  (unless (%observability-safe-data-p value)
    (funcall error-function
             (format nil "~A must contain only safe serializable data." description)))
  (%observability-copy-data value))

(defun %observability-callable-p (value)
  (or (functionp value)
      (and (symbolp value) (fboundp value))))

(defun %observability-function (value description error-function)
  (cond
    ((functionp value) value)
    ((and (symbolp value) (fboundp value)) (symbol-function value))
    (t (funcall error-function
                (format nil "~A must be a function or fbound symbol, got ~S."
                        description value)))))

(defun %observability-hook-invalid (reason)
  (error 'invalid-observability-hook :reason reason))

(defun %observability-normalize-hook-id (id default)
  (cond
    ((null id) default)
    ((and (symbolp id) id) id)
    ((%observability-non-empty-string-p id) (copy-seq id))
    (t (%observability-hook-invalid
        (format nil "Observability hook id must be NIL, a non-nil symbol, or a non-empty string, got ~S."
                id)))))

(defun %observability-validate-session-id (session-id error-function)
  (when (and session-id (not (%observability-non-empty-string-p session-id)))
    (funcall error-function
             (format nil "Observability session id must be NIL or a non-empty string, got ~S."
                     session-id)))
  session-id)

(defun %observability-event-info (event encoded session-id)
  (list :event event
        :encoded encoded
        :event-type (session-event-type event)
        :sequence (session-event-sequence event)
        :turn (session-event-turn event)
        :step (session-event-step event)
        :session-id session-id))
