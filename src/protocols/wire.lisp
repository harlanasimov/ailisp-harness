(in-package #:lisp-harness.protocols)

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

(defun json->protocol-data (value)
  "Convert parsed JSON VALUE into safe Lisp control wire data."
  (json->transport-data value))

(defun protocol-data->json (value)
  "Convert safe Lisp control data VALUE into JSON encoder values."
  (transport-data->json value))
