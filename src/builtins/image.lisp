(in-package #:lisp-harness.builtins)

;;; Guarded image inspection tool

(defun %tool-read-image-definition ()
  (make-tool-definition
   :id :read_image
   :description
   "Read a PNG/JPEG/GIF/WebP image inside workspace roots into a bounded attachment and return locator/media metadata JSON."
   :parameters
   (list (make-tool-parameter :name :path :type 'string :required-p t
                              :description "Image path inside permitted roots.")
         (make-tool-parameter :name :alt-text :type '(or null string) :default nil
                              :description "Optional alt text."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun builtin-image-definitions ()
  (list (%tool-read-image-definition)))

(defun %read-image-descriptor-json (attachment alt-text)
  (json-encode
   (make-json-object
    (list (cons "attachment_id" (attachment-id attachment))
          (cons "locator" (attachment-locator attachment))
          (cons "kind" (string-downcase (symbol-name (attachment-kind attachment))))
          (cons "media_type" (attachment-media-type attachment))
          (cons "name" (or (attachment-name attachment) :null))
          (cons "size" (attachment-size attachment))
          (cons "digest" (attachment-digest attachment))
          (cons "alt_text" (or alt-text :null))))))

(defun %make-read-image-handler (workspace-directory attachment-store)
  (lambda (arguments execution-context)
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (path (%resolve-workspace-path workspace-directory (getf arguments :path)))
           (canonical (%authorized-regular-file execution-context path))
           (alt-text (getf arguments :alt-text)))
      (when (and alt-text (not (stringp alt-text)))
        (%builtin-error "read_image :alt-text must be NIL or a string."))
      (handler-case
          (let ((attachment
                  (attachment-store-ingest-file
                   attachment-store canonical
                   :kind :image
                   :metadata (when alt-text (list :alt-text alt-text)))))
            (%read-image-descriptor-json attachment alt-text))
        (attachment-error (condition)
          (%builtin-error "Could not read image ~A: ~A"
                          (namestring canonical) condition))
        (error (condition)
          (%builtin-error "Could not read image ~A: ~A"
                          (namestring canonical) condition))))))

(defun make-image-handlers (workspace-directory attachment-store)
  (list :read_image (%make-read-image-handler workspace-directory attachment-store)))
