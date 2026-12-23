(in-package #:ailh-protocols)

;;; Versioned NDJSON event envelope built on event-registry handlers

(defun %protocol-json-default-event-envelope (event)
  (protocol-json-object
   (list (cons "schema" "ailisp-harness.run.event")
         (cons "version" 1)
         (cons "type" (string-downcase (symbol-name (getf event :type))))
         (cons "sequence" (or (getf event :sequence) :null))
         (cons "run_id"
               (let ((run-id (getf (getf event :data) :run-id)))
                 (if run-id (protocol-json-value run-id) :null)))
         (cons "data" (protocol-json-value (getf event :data))))))

(defun protocol-json-event-envelope (event)
  "Return the versioned NDJSON envelope for control EVENT.

Mappings use registered handlers under :NDJSON/:ENVELOPE with a :DEFAULT
fallback registered by this module."
  (call-event-handler (current-event-registry)
                      :ndjson
                      (getf event :type)
                      (list event)
                      :name :envelope
                      :default nil))

(register-event-handler (current-event-registry)
                        :ndjson
                        :default
                        #'%protocol-json-default-event-envelope
                        :name :envelope)
