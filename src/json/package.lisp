(defpackage #:lisp-harness.json
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error)
  (:documentation "Shared JSON codec, value conversion, and JSON Schema validation.

This provider-independent layer is used by providers, integrations, protocols,
CLI, builtins, and observability.")
  (:export
   ;; Conditions
   #:json-error
   #:json-error-position
   #:json-error-message
   #:invalid-json
   #:json-schema-error
   #:json-schema-error-reason
   ;; JSON value model and codec
   #:<json-object>
   #:make-json-object
   #:json-object-p
   #:json-object-entries
   #:json-object-get
   #:json-object-has-key-p
   #:<json-array>
   #:make-json-array
   #:json-array-p
   #:json-array-items
   #:json-decode
   #:json-encode
   ;; Conversion helpers
   #:json-key->keyword
   #:json-key->string
   #:json-null-p
   #:json-boolean-p
   #:json-type-matches-p
   #:json-equal-p
   #:json-value->lisp
   #:json-plist-with-symbol-keys-p
   #:lisp-value->json
   #:json->cl-default
   #:schema-field
   #:schema-type-list
   #:schema-single-type
   #:schema-property-keyword
   #:schema-properties
   #:schema-property-description
   #:schema-default-present-p
   #:schema-cl-type
   #:validate-json-schema-value
   #:cl-value->json
   #:tool-args->json))
