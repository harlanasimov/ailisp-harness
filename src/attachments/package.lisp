(defpackage #:lisp-harness.attachments
  (:use #:cl)
  (:import-from #:lisp-harness.config
                #:config-default-value
                #:default-config-schema-registry
                #:normalize-config-plist)
  (:import-from #:lisp-harness.kernel
                #:harness-error)
  (:import-from #:lisp-harness.llm
                #:<image-block>
                #:make-image-block
                #:<file-block>
                #:make-file-block)
  (:import-from #:lisp-harness.platform
                #:make-lock
                #:with-lock
)
  (:documentation "Bounded local attachment storage, base64/media helpers, and content-block adapters.")
  (:export
   ;; Conditions
   #:attachment-error
   #:attachment-error-reason
   #:invalid-attachment
   #:attachment-limit-exceeded
   #:attachment-not-found
   #:attachment-not-found-locator
   ;; Defaults
   #:+attachment-max-files+
   #:+attachment-max-image-bytes+
   #:+attachment-max-file-bytes+
   #:+attachment-max-total-bytes+
   #:+attachment-supported-image-media-types+
   ;; Base64/media helpers
   #:base64-encode-bytes
   #:base64-decode-string
   #:octet-digest
   #:image-media-type-from-bytes
   #:supported-image-media-type-p
   #:media-type-from-filename
   ;; Attachment model and store
   #:<attachment>
   #:make-attachment
   #:attachment-id
   #:attachment-kind
   #:attachment-media-type
   #:attachment-name
   #:attachment-size
   #:attachment-digest
   #:attachment-locator
   #:attachment-bytes
   #:attachment-metadata
   #:attachment-descriptor
   #:attachment-image-p
   #:attachment-file-p
   #:<attachment-store>
   #:make-attachment-store
   #:attachment-store-directory
   #:attachment-store-max-files
   #:attachment-store-max-image-bytes
   #:attachment-store-max-file-bytes
   #:attachment-store-max-total-bytes
   #:attachment-store-count
   #:attachment-store-total-bytes
   #:attachment-store-summary
   #:attachment-store-find
   #:attachment-store-get-attachment
   #:attachment-store-get
   #:attachment-store-exists-p
   #:attachment-store-ingest-bytes
   #:attachment-store-ingest-file
   #:attachment-store-clear
   ;; Content-block adapters
   #:attachment->image-block
   #:attachment->file-block))
