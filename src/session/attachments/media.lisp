(in-package #:ailh-attachments)

;;; Image sniffing and media-type helpers

(defparameter +attachment-supported-image-media-types+
  '("image/png" "image/jpeg" "image/gif" "image/webp")
  "Supported local image media types for multimodal attachments.")

(defun %octets-prefix-p (bytes prefix &optional (offset 0))
  (and (<= (+ offset (length prefix)) (length bytes))
       (loop for index from 0 below (length prefix)
             always (= (aref bytes (+ offset index))
                       (aref (coerce prefix '(vector (unsigned-byte 8)))
                             index)))))

(defun image-media-type-from-bytes (bytes)
  "Return a supported image media type sniffed from BYTES, or NIL."
  (%check-octets bytes)
  (cond
    ((%octets-prefix-p bytes #(137 80 78 71 13 10 26 10)) "image/png")
    ((%octets-prefix-p bytes #(255 216 255)) "image/jpeg")
    ((and (>= (length bytes) 6)
          (or (%octets-prefix-p bytes #(71 73 70 56 55 97))
              (%octets-prefix-p bytes #(71 73 70 56 57 97))))
     "image/gif")
    ((and (>= (length bytes) 12)
          (%octets-prefix-p bytes #(82 73 70 70))
          (%octets-prefix-p bytes #(87 69 66 80) 8))
     "image/webp")
    (t nil)))

(defun supported-image-media-type-p (media-type)
  "Return true when MEDIA-TYPE is a supported image media type."
  (and (stringp media-type)
       (member (string-downcase media-type)
               +attachment-supported-image-media-types+
               :test #'string=)
       t))

(defun media-type-from-filename (filename)
  "Return a conservative media type guessed from FILENAME's extension."
  (when (or (stringp filename) (pathnamep filename))
    (let* ((path (if (pathnamep filename) filename (pathname filename)))
           (type (string-downcase (or (pathname-type path) ""))))
      (cond
        ((string= type "png") "image/png")
        ((member type '("jpg" "jpeg") :test #'string=) "image/jpeg")
        ((string= type "gif") "image/gif")
        ((string= type "webp") "image/webp")
        ((string= type "txt") "text/plain")
        ((member type '("md" "markdown") :test #'string=) "text/markdown")
        ((string= type "json") "application/json")
        ((member type '("lisp" "lsp" "cl" "asd") :test #'string=) "text/plain")
        ((string= type "pdf") "application/pdf")
        ((string= type "csv") "text/csv")
        (t "application/octet-stream")))))
