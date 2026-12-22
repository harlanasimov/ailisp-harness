(in-package #:lisp-harness.protocols)

;;; JSON <-> safe control wire data conversion

(defun %protocol-proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun %protocol-plist-p (value)
  (and (consp value)
       (%protocol-proper-list-p value)
       (evenp (length value))
       (not (every #'keywordp value))
       (let ((seen (make-hash-table :test #'eq)))
         (loop for (key nil) on value by #'cddr
               always (and (keywordp key)
                           (not (nth-value 1 (gethash key seen)))
                           (setf (gethash key seen) t))))))

(defun protocol-json-key (key)
  "Convert a Lisp control key into a snake_case JSON object key."
  (let ((name (cond
                ((keywordp key) (symbol-name key))
                ((symbolp key) (symbol-name key))
                ((stringp key) key)
                (t (princ-to-string key)))))
    (string-downcase (substitute #\_ #\- name))))

(defun protocol-json-keyword (key)
  "Convert a JSON object string key into a keyword control key."
  (unless (stringp key)
    (error 'protocol-adapter-error
           :reason (format nil "JSON object key must be a string, got ~S." key)))
  (intern (string-upcase (substitute #\- #\_ key)) :keyword))

(defun json->protocol-data (value)
  "Convert parsed JSON VALUE into safe Lisp control wire data."
  (cond
    ((json-object-p value)
     (loop for (key . item) in (json-object-entries value)
           append (list (protocol-json-keyword key)
                        (json->protocol-data item))))
    ((json-array-p value)
     (mapcar #'json->protocol-data (json-array-items value)))
    ((eq value :true) t)
    ((member value '(:false :null) :test #'eq) nil)
    ((or (stringp value) (numberp value)) value)
    (t value)))

(defun protocol-data->json (value)
  "Convert safe Lisp control data VALUE into JSON encoder values."
  (cond
    ((or (json-object-p value) (json-array-p value)) value)
    ((eq value t) t)
    ((null value) :null)
    ((member value '(:true :false :null) :test #'eq) value)
    ((keywordp value) (string-downcase (symbol-name value)))
    ((symbolp value) (string-downcase (symbol-name value)))
    ((stringp value) value)
    ((realp value) value)
    ((pathnamep value) (namestring value))
    ((characterp value) (string value))
    ((and (consp value) (%protocol-plist-p value))
     (make-json-object
      (loop for (key item) on value by #'cddr
            collect (cons (protocol-json-key key)
                          (protocol-data->json item)))))
    ((%protocol-proper-list-p value)
     (make-json-array (mapcar #'protocol-data->json value)))
    (t (princ-to-string value))))
