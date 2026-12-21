(in-package #:lisp-harness.cli)

;;; Stable JSON/NDJSON serialization helpers

(defun %cli-json-key (key)
  (let ((name (cond
                ((keywordp key) (symbol-name key))
                ((symbolp key) (symbol-name key))
                ((stringp key) key)
                (t (princ-to-string key)))))
    (string-downcase (substitute #\_ #\- name))))

(defun %cli-json-plist-p (value)
  (and (consp value)
       (keywordp (car value))
       (evenp (length value))))

(defun cli-json-value (value)
  "Convert Lisp control/CLI data VALUE into an encoder-friendly JSON value."
  (cond
    ((or (json-object-p value) (json-array-p value)) value)
    ((stringp value) value)
    ((realp value) value)
    ((eq value t) t)
    ((null value) :null)
    ((member value '(:true :false :null) :test #'eq) value)
    ((keywordp value) (string-downcase (symbol-name value)))
    ((symbolp value) (string-downcase (symbol-name value)))
    ((pathnamep value) (namestring value))
    ((%cli-json-plist-p value)
     (make-json-object
      (loop for (key item) on value by #'cddr
            collect (cons (%cli-json-key key) (cli-json-value item)))))
    ((listp value)
     (make-json-array (mapcar #'cli-json-value value)))
    (t (princ-to-string value))))

(defun cli-json-encode (value)
  "Encode VALUE as JSON using Lisp plist/list conventions."
  (json-encode (cli-json-value value)))

(defun cli-json-event-envelope (event)
  "Return the versioned NDJSON envelope object for control EVENT."
  (make-json-object
   (list (cons "schema" "lisp-harness.run.event")
         (cons "version" 1)
         (cons "type" (string-downcase (symbol-name (getf event :type))))
         (cons "sequence" (or (getf event :sequence) :null))
         (cons "run_id"
               (let ((run-id (getf (getf event :data) :run-id)))
                 (if run-id (cli-json-value run-id) :null)))
         (cons "data" (cli-json-value (getf event :data))))))

(defun cli-json-error-envelope (condition &key code sequence run-id)
  "Return a JSON error envelope for CONDITION."
  (make-json-object
   (list (cons "schema" "lisp-harness.run.event")
         (cons "version" 1)
         (cons "type" "cli.error")
         (cons "sequence" (or sequence :null))
         (cons "run_id" (if run-id run-id :null))
         (cons "data"
               (make-json-object
                (list (cons "code" (cli-json-value (or code :error)))
                      (cons "message" (princ-to-string condition))))))))

(defun %cli-json-write (stream object)
  (write-string (json-encode object) stream)
  (terpri stream)
  (finish-output stream))
