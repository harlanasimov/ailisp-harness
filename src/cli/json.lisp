(in-package #:ailh-cli)

;;; Stable JSON/NDJSON serialization helpers over public protocol helpers

(defun cli-json-value (value)
  "Convert Lisp control/CLI data VALUE into an encoder-friendly JSON value."
  (protocol-json-value value))

(defun cli-json-encode (value)
  "Encode VALUE as JSON using Lisp plist/list conventions."
  (protocol-json-encode value))

(defun cli-json-event-envelope (event)
  "Return the versioned NDJSON envelope object for control EVENT.

Mappings are registered handlers under :NDJSON/:ENVELOPE with a :DEFAULT
fallback owned by the protocol layer."
  (protocol-json-event-envelope event))

(defun cli-json-error-envelope (condition &key code sequence run-id)
  "Return a JSON error envelope for CONDITION."
  (protocol-json-object
   (list (cons "schema" "ailisp-harness.run.event")
         (cons "version" 1)
         (cons "type" "cli.error")
         (cons "sequence" (or sequence :null))
         (cons "run_id" (if run-id run-id :null))
         (cons "data"
               (protocol-json-object
                (list (cons "code" (cli-json-value (or code :error)))
                      (cons "message" (princ-to-string condition))))))))

(defun %cli-json-write (stream object)
  (write-string (protocol-json-encode object) stream)
  (terpri stream)
  (finish-output stream))
