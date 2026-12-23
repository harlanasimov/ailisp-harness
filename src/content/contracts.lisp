(in-package #:ailh-content)

;;; Shared artifact/attachment identity, locator, media-type, and digest contracts

(defparameter +artifact-locator-scheme+ "artifact://"
  "URI scheme prefix for content-addressed artifact locators.")

(defparameter +attachment-locator-scheme+ "attachment://"
  "URI scheme prefix for attachment locators.")

(defun %proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %plist-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %string-prefix-p (prefix string)
  (and (<= (length prefix) (length string))
       (string= prefix string :end1 (length prefix) :end2 (length prefix))))

(defun content-id-p (value)
  "Return true when VALUE is a safe non-empty content identifier."
  (and (%non-empty-string-p value)
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\- #\_ #\.) :test #'char=)))
              value)
       (not (member value '("." "..") :test #'string=))))

(defun content-media-type-p (value)
  "Return true when VALUE is a non-empty media-type token string."
  (and (%non-empty-string-p value)
       (every (lambda (character)
                (and (graphic-char-p character)
                     (not (member character '(#\Space #\Tab #\Newline #\Return)
                                  :test #'char=))))
              value)))

(defun content-digest-p (value)
  "Return true when VALUE is a 16-character hexadecimal content digest."
  (and (stringp value)
       (= 16 (length value))
       (every (lambda (character)
                (not (null (digit-char-p character 16))))
              value)))

(defun %character-string-copy (string)
  (let ((copy (make-array (length string) :element-type 'character)))
    (loop for index below (length string)
          do (setf (aref copy index) (char string index)))
    copy))

(defun %normalize-canonical-form (form)
  (cond
    ((stringp form) (%character-string-copy form))
    ((consp form)
     (cons (%normalize-canonical-form (car form))
           (%normalize-canonical-form (cdr form))))
    (t form)))

(defun %canonical-sexp-string (form &key normalize-strings)
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*print-length* nil)
          (*print-level* nil))
      (prin1-to-string
       (if normalize-strings
           (%normalize-canonical-form form)
           form)))))

(defun %fnv1a-64-string (string)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for character across string
          do (setf hash (logand mask (logxor hash (char-code character)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))

(defun content-digest (value)
  "Return a deterministic 16-character uppercase FNV-1a hex digest for VALUE."
  (%fnv1a-64-string (%canonical-sexp-string value :normalize-strings t)))

(defun %legacy-content-digest (content)
  "Return the previous digest for CONTENT so old base-string artifact ids resolve.
The previous canonical printer rendered SBCL base-strings as character arrays;
new content digests normalize strings so internal string representations cannot
change artifact identity."
  (cond
    ((not (and (stringp content)
               (every (lambda (character) (<= (char-code character) 255)) content)))
     (content-digest (list :content content)))
    (t
     (let ((base (make-string (length content) :element-type 'base-char)))
       (loop for index below (length content)
             do (setf (char base index) (char content index)))
       (%fnv1a-64-string
        (%canonical-sexp-string (list :content base)))))))

(defun %content-locator-id (locator scheme)
  (when (and (stringp locator)
             (%string-prefix-p scheme locator))
    (let ((id (subseq locator (length scheme))))
      (and (content-id-p id) id))))

(defun content-locator-p (locator &optional scheme)
  "Return true when LOCATOR is a `scheme://id` locator, optionally for SCHEME."
  (and (stringp locator)
       (let ((position (search "://" locator)))
         (and position (> position 0)
              (let ((actual (subseq locator 0 (+ position 3)))
                    (id (subseq locator (+ position 3))))
                (and (or (null scheme) (string= actual scheme))
                     (content-id-p id)))))))

(defun content-locator-scheme (locator)
  "Return the scheme prefix (including `://`) of LOCATOR, or NIL."
  (when (stringp locator)
    (let ((position (search "://" locator)))
      (when (and position (> position 0)
                 (content-locator-p locator))
        (subseq locator 0 (+ position 3))))))

(defun content-locator-id (locator)
  "Return the identifier portion of a content locator, or NIL."
  (when (content-locator-p locator)
    (let ((position (search "://" locator)))
      (subseq locator (+ position 3)))))

(defun artifact-id-p (value)
  "Return true when VALUE satisfies the artifact identity contract."
  (content-id-p value))

(defun artifact-media-type-p (value)
  "Return true when VALUE satisfies the artifact media-type contract."
  (content-media-type-p value))

(defun artifact-digest-p (value)
  "Return true when VALUE satisfies the artifact digest contract."
  (content-digest-p value))

(defun make-artifact-locator (id)
  "Return the canonical `artifact://<id>` locator for ID."
  (unless (artifact-id-p id)
    (error 'invalid-artifact
           :reason (format nil "Artifact id must satisfy the content-id contract, got ~S." id)))
  (format nil "~A~A" +artifact-locator-scheme+ id))

(defun artifact-locator-p (locator)
  "Return true when LOCATOR is a valid `artifact://<id>` locator."
  (not (null (%content-locator-id locator +artifact-locator-scheme+))))

(defun %content-instance-p (value class-name)
  (let ((class (find-class class-name nil)))
    (and class (typep value class))))

(defun artifact-locator-id (locator-or-artifact)
  "Return the artifact id for an ARTIFACT, locator, or raw id string."
  (cond
    ((%content-instance-p locator-or-artifact 'artifact)
     (artifact-id locator-or-artifact))
    ((stringp locator-or-artifact)
     (if (artifact-locator-p locator-or-artifact)
         (%content-locator-id locator-or-artifact +artifact-locator-scheme+)
         (and (artifact-id-p locator-or-artifact) locator-or-artifact)))
    (t nil)))

(defun attachment-id-p (value)
  "Return true when VALUE satisfies the attachment identity contract."
  (content-id-p value))

(defun attachment-media-type-p (value)
  "Return true when VALUE satisfies the attachment media-type contract."
  (content-media-type-p value))

(defun attachment-digest-p (value)
  "Return true when VALUE satisfies the attachment digest contract."
  (content-digest-p value))

(defun make-attachment-locator (id)
  "Return the canonical `attachment://<id>` locator for ID."
  (unless (attachment-id-p id)
    (error 'invalid-attachment
           :reason (format nil "Attachment id must satisfy the content-id contract, got ~S." id)))
  (format nil "~A~A" +attachment-locator-scheme+ id))

(defun attachment-locator-p (locator)
  "Return true when LOCATOR is a valid `attachment://<id>` locator."
  (not (null (%content-locator-id locator +attachment-locator-scheme+))))

(defun attachment-locator-id (locator-or-attachment)
  "Return the attachment id for an ATTACHMENT, locator, or raw id string."
  (cond
    ((%content-instance-p locator-or-attachment 'attachment)
     (attachment-id locator-or-attachment))
    ((stringp locator-or-attachment)
     (if (attachment-locator-p locator-or-attachment)
         (%content-locator-id locator-or-attachment +attachment-locator-scheme+)
         (and (attachment-id-p locator-or-attachment) locator-or-attachment)))
    (t nil)))
