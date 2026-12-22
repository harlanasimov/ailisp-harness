(in-package #:ailh-cli)

;;; Stable JSON/NDJSON serialization helpers

(defun %cli-json-key (key)
  (json-key-to-string key))

(defun %cli-json-plist-p (value)
  (and (consp value)
       (keywordp (car value))
       (evenp (length value))))

(defun cli-json-value (value)
  "Convert Lisp control/CLI data VALUE into an encoder-friendly JSON value."
  (lisp-value-to-json value
                    :key-function #'%cli-json-key
                    :plist-predicate #'%cli-json-plist-p
                    :true-value t
                    :nil-value :null
                    :preserve-json-keywords-p t
                    :vector-as-json-array-p nil
                    :pathname-as-string-p t))

(defun cli-json-encode (value)
  "Encode VALUE as JSON using Lisp plist/list conventions."
  (json-encode (cli-json-value value)))

(defun %cli-json-default-event-envelope (event)
  (make-json-object
   (list (cons "schema" "ailisp-harness.run.event")
         (cons "version" 1)
         (cons "type" (string-downcase (symbol-name (getf event :type))))
         (cons "sequence" (or (getf event :sequence) :null))
         (cons "run_id"
               (let ((run-id (getf (getf event :data) :run-id)))
                 (if run-id (cli-json-value run-id) :null)))
         (cons "data" (cli-json-value (getf event :data))))))

(defun cli-json-event-envelope (event)
  "Return the versioned NDJSON envelope object for control EVENT.

Mappings are registered handlers under :NDJSON/:ENVELOPE with an event-type
override and a :DEFAULT fallback."
  (call-event-handler (current-event-registry)
                      :ndjson
                      (getf event :type)
                      (list event)
                      :name :envelope
                      :default nil))

(register-event-handler (current-event-registry)
                        :ndjson
                        :default
                        #'%cli-json-default-event-envelope
                        :name :envelope)

(defun cli-json-error-envelope (condition &key code sequence run-id)
  "Return a JSON error envelope for CONDITION."
  (make-json-object
   (list (cons "schema" "ailisp-harness.run.event")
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
