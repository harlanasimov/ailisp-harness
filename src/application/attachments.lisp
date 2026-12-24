(in-package #:ailh-application)

;;; Multimodal attachment store adapters

(defun application-ingest-file-attachment
    (store canonical kind source roots raw-path)
  "Ingest CANONICAL into attachment STORE and return (values block record)."
  (handler-case
      (let* ((attachment
               (attachment-store-ingest-file
                store canonical
                :kind kind
                :name (file-namestring canonical)))
             (id (attachment-id attachment))
             (record
               (list :name (or (attachment-name attachment)
                               (file-namestring canonical))
                     :path (enough-namestring canonical (first roots))
                     :bytes (attachment-size attachment)
                     :source source
                     :kind (attachment-kind attachment)
                     :attachment-id id
                     :locator (attachment-locator attachment)
                     :media-type (attachment-media-type attachment)))
             (block
               (if (eq kind :image)
                   (attachment-to-image-block attachment :include-data t)
                   (attachment-to-file-block attachment :include-data t))))
        (values block record))
    (attachment-error (condition)
      (error 'application-error
             :reason (format nil "Attachment ~A rejected: ~A"
                             raw-path condition)))
    (error (condition)
      (error 'application-error
             :reason (format nil "Could not read attachment ~A: ~A"
                             raw-path condition)))))
