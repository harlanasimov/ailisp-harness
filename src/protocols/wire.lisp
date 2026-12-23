(in-package #:ailh-protocols)

;;; JSON <-> safe control wire data conversion

(defun protocol-json-key (key)
  "Convert a Lisp control key into a snake_case JSON object key."
  (transport-json-key key))

(defun protocol-json-keyword (key)
  "Convert a JSON object string key into a keyword control key."
  (handler-case (transport-json-keyword key)
    (json-schema-error (condition)
      (error 'protocol-adapter-error
             :reason (json-schema-error-reason condition)))))

(defun json-to-protocol-data (value)
  "Convert parsed JSON VALUE into safe Lisp control wire data."
  (json-to-transport-data value))

(defun protocol-data-to-json (value)
  "Convert safe Lisp control data VALUE into JSON encoder values."
  (transport-data-to-json value))

(defun %protocol-console-plist-p (value)
  (and (consp value)
       (keywordp (car value))
       (evenp (length value))))

(defun protocol-json-value (value)
  "Convert Lisp console/event VALUE into JSON encoder values."
  (lisp-value-to-json value
                      :key-function #'protocol-json-key
                      :plist-predicate #'%protocol-console-plist-p
                      :true-value t
                      :nil-value :null
                      :preserve-json-keywords-p t
                      :vector-as-json-array-p nil
                      :pathname-as-string-p t))

(defun protocol-json-encode (value)
  "Encode VALUE as JSON using console/event conventions."
  (json-encode (protocol-json-value value)))

(defun protocol-json-object (entries)
  "Construct a JSON object from ENTRIES (an alist of string keys to values)."
  (make-json-object entries))

(defun protocol-json-array (items)
  "Construct a JSON array from ITEMS."
  (make-json-array items))

(defun protocol-json-object-p (value)
  "Return true when VALUE is a JSON object."
  (json-object-p value))

(defun protocol-json-array-p (value)
  "Return true when VALUE is a JSON array."
  (json-array-p value))
