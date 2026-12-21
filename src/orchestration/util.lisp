(in-package #:lisp-harness.orchestration)

(defun %proper-list-p (object)
  (let ((slow object)
        (fast object))
    (loop
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast)
            slow (cdr slow))
      (when (eq slow fast)
        (return nil)))))

(defun %plist-p (object)
  (and (%proper-list-p object) (evenp (length object))))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %validate-metadata (metadata condition-maker)
  (unless (%plist-p metadata)
    (funcall condition-maker
             (format nil "Metadata must be a property list, got ~S." metadata)))
  (loop for (key nil) on metadata by #'cddr
        do (unless (and key (symbolp key))
             (funcall condition-maker
                      (format nil "Metadata key ~S must be a non-nil symbol." key))))
  metadata)

(defun %validate-symbol-list (values description condition-maker)
  (unless (and (%proper-list-p values)
               (every (lambda (value) (and value (symbolp value))) values))
    (funcall condition-maker
             (format nil "~A must be a list of non-nil symbols, got ~S."
                      description values)))
  (copy-list values))

(defun %read-utf8-file (pathname)
  (with-open-file (stream pathname :direction :input :external-format :utf-8)
    (with-output-to-string (output)
      (loop for character = (read-char stream nil nil)
            while character
            do (write-char character output)))))

(defun %string-trim-whitespace (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))
