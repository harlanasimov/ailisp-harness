(in-package #:ailh-content)

(register-default-config-domain :attachment
  :description "Multimodal attachment store directory and byte/count bounds."
  :fields
  (list
        (config-field-spec :attachment-directory :path :allow-nil t :default nil
           :description "File-backed local attachment store directory; omitted in runtime config uses the user state attachments directory, NIL is memory.")
        (config-field-spec :attachment-max-files :positive-integer :default 8
           :description "Maximum retained multimodal attachments.")
        (config-field-spec :attachment-max-image-bytes :positive-integer :default (* 2 1024 1024)
           :description "Per-image attachment byte bound.")
        (config-field-spec :attachment-max-file-bytes :positive-integer :default (* 1024 1024)
           :description "Per-file attachment byte bound.")
        (config-field-spec :attachment-max-total-bytes :positive-integer :default (* 4 1024 1024)
           :description "Total attachment store byte bound.")))

;;; Attachment model, bounded store, and content blocks

(defun %attachment-schema-default (key)
  (multiple-value-bind (value supplied-p)
      (config-default-value (default-config-schema-registry) :attachment key)
    (unless supplied-p
      (error 'invalid-attachment
             :reason (format nil "Missing :attachment schema default for ~S." key)))
    value))

(defparameter +attachment-max-files+ (%attachment-schema-default :attachment-max-files))
(defparameter +attachment-max-image-bytes+
  (%attachment-schema-default :attachment-max-image-bytes))
(defparameter +attachment-max-file-bytes+
  (%attachment-schema-default :attachment-max-file-bytes))
(defparameter +attachment-max-total-bytes+
  (%attachment-schema-default :attachment-max-total-bytes))

(defun %safe-metadata-p (value &optional (depth 0))
  (when (> depth 16)
    (return-from %safe-metadata-p nil))
  (cond
    ((or (null value) (eq value t)) t)
    ((keywordp value) t)
    ((or (stringp value) (realp value) (pathnamep value)) t)
    ((and (listp value) (%proper-list-p value) (<= (length value) 1024))
     (every (lambda (item) (%safe-metadata-p item (1+ depth))) value))
    (t nil)))

(defclass attachment ()
  ((id :initarg :id :reader attachment-id)
   (kind :initarg :kind :reader attachment-kind)
   (media-type :initarg :media-type :reader attachment-media-type)
   (name :initarg :name :initform nil :reader attachment-name)
   (size :initarg :size :reader attachment-size)
   (digest :initarg :digest :reader attachment-digest)
   (bytes :initarg :bytes :reader %attachment-bytes)
   (metadata :initarg :metadata :initform nil :reader %attachment-metadata))
  (:documentation "Immutable bounded local attachment stored in an ATTACHMENT-STORE."))

(defmethod initialize-instance :after ((attachment attachment) &key)
  (let ((id (attachment-id attachment))
        (kind (attachment-kind attachment))
        (media-type (attachment-media-type attachment))
        (name (attachment-name attachment))
        (size (attachment-size attachment))
        (digest (attachment-digest attachment))
        (bytes (%attachment-bytes attachment))
        (metadata (%attachment-metadata attachment)))
    (unless (attachment-id-p id)
      (error 'invalid-attachment
             :reason (format nil "Invalid attachment id ~S." id)))
    (unless (member kind '(:image :file) :test #'eq)
      (error 'invalid-attachment
             :reason (format nil "Attachment kind must be :IMAGE or :FILE, got ~S." kind)))
    (unless (attachment-media-type-p media-type)
      (error 'invalid-attachment
             :reason (format nil "Attachment media type must satisfy the content media-type contract, got ~S."
                             media-type)))
    (unless (or (null name) (%non-empty-string-p name))
      (error 'invalid-attachment
             :reason (format nil "Attachment name must be NIL or a non-empty string, got ~S."
                             name)))
    (%check-octets bytes)
    (unless (and (integerp size) (= size (length bytes)))
      (error 'invalid-attachment
             :reason (format nil "Attachment size ~S does not match byte length ~D."
                             size (length bytes))))
    (unless (attachment-digest-p digest)
      (error 'invalid-attachment :reason "Attachment digest must be a 16-character hexadecimal digest."))
    (unless (string-equal digest (octet-digest bytes))
      (error 'invalid-attachment
             :reason (format nil "Attachment digest ~A does not match bytes digest ~A."
                             digest (octet-digest bytes))))
    (unless (%safe-metadata-p metadata)
      (error 'invalid-attachment :reason "Attachment metadata must be a safe bounded plist."))
    (setf (slot-value attachment 'bytes) (copy-seq bytes)
          (slot-value attachment 'metadata) (copy-tree metadata))))

(defun make-attachment (&key id kind media-type name size digest bytes metadata)
  "Create a validated immutable ATTACHMENT."
  (make-instance 'attachment
                 :id id
                 :kind kind
                 :media-type media-type
                 :name name
                 :size size
                 :digest digest
                 :bytes bytes
                 :metadata metadata))

(defun attachment-bytes (attachment)
  "Return a fresh octet copy of ATTACHMENT's bytes."
  (check-type attachment attachment)
  (copy-seq (%attachment-bytes attachment)))

(defun attachment-metadata (attachment)
  "Return a fresh copy of ATTACHMENT's metadata plist."
  (check-type attachment attachment)
  (copy-tree (%attachment-metadata attachment)))

(defun attachment-locator (attachment)
  "Return the stable attachment:// locator for ATTACHMENT."
  (check-type attachment attachment)
  (make-attachment-locator (attachment-id attachment)))

(defun attachment-image-p (attachment)
  "Return true when ATTACHMENT is an image attachment."
  (check-type attachment attachment)
  (eq (attachment-kind attachment) :image))

(defun attachment-file-p (attachment)
  "Return true when ATTACHMENT is a file attachment."
  (check-type attachment attachment)
  (eq (attachment-kind attachment) :file))

(defun attachment-descriptor (attachment)
  "Return a safe metadata plist for ATTACHMENT (does not include raw bytes)."
  (check-type attachment attachment)
  (list :attachment-id (attachment-id attachment)
        :kind (attachment-kind attachment)
        :locator (attachment-locator attachment)
        :media-type (attachment-media-type attachment)
        :name (attachment-name attachment)
        :size (attachment-size attachment)
        :digest (attachment-digest attachment)
        :metadata (attachment-metadata attachment)))

;;; Store

(defclass attachment-store ()
  ((directory :initarg :directory :initform nil
              :reader attachment-store-directory)
   (entries :initform (make-hash-table :test #'equal)
            :reader %attachment-store-entries)
   (total-bytes :initform 0 :accessor %attachment-store-total-bytes)
   (max-files :initarg :max-files :initform +attachment-max-files+
              :reader attachment-store-max-files)
   (max-image-bytes :initarg :max-image-bytes
                    :initform +attachment-max-image-bytes+
                    :reader attachment-store-max-image-bytes)
   (max-file-bytes :initarg :max-file-bytes
                   :initform +attachment-max-file-bytes+
                   :reader attachment-store-max-file-bytes)
   (max-total-bytes :initarg :max-total-bytes
                    :initform +attachment-max-total-bytes+
                    :reader attachment-store-max-total-bytes)
   (lock :initform (make-lock :name "attachment-store")
         :reader %attachment-store-lock))
  (:documentation "Bounded attachment store; memory-backed by default or file-backed with a directory."))

(defmacro %with-attachment-lock ((store) &body body)
  `(with-lock ((%attachment-store-lock ,store))
     ,@body))

(defun %attachment-meta-path (store id)
  (merge-pathnames (format nil "~A.meta" id)
                   (uiop:ensure-directory-pathname
                    (attachment-store-directory store))))

(defun %attachment-bytes-path (store id)
  (merge-pathnames (format nil "~A.bytes" id)
                   (uiop:ensure-directory-pathname
                    (attachment-store-directory store))))

(defun %read-safe-sexp-file (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (let ((*read-eval* nil)
          (*package* (find-package '#:common-lisp-user))
          (*readtable* (copy-readtable nil))
          (eof (gensym "EOF")))
      (let ((form (read stream nil eof)))
        (when (eq form eof)
          (error 'invalid-attachment
                 :reason (format nil "Attachment metadata file ~A is empty." path)))
        (let ((trailing (read stream nil eof)))
          (unless (eq trailing eof)
            (error 'invalid-attachment
                   :reason (format nil "Attachment metadata file ~A contains trailing data." path))))
        form))))

(defun %write-safe-sexp-file (path form)
  (let ((temporary (make-pathname
                    :name (format nil ".~A.tmp" (pathname-name path))
                    :type (pathname-type path)
                    :defaults path)))
    (unwind-protect
         (progn
           (with-open-file (stream temporary :direction :output :if-exists :supersede
                                               :if-does-not-exist :create :external-format :utf-8)
             (with-standard-io-syntax
               (let ((*print-readably* t)
                     (*print-pretty* nil)
                     (*print-circle* nil)
                     (*package* (find-package '#:common-lisp-user)))
                 (prin1 form stream)
                 (terpri stream))))
           (rename-file temporary path))
      (when (probe-file temporary)
        (ailh-kernel:with-cleanup-errors-ignored
          (delete-file temporary))))))

(defun %read-octets-file (path &key limit)
  (with-open-file (stream path :direction :input :element-type '(unsigned-byte 8))
    (let ((octets '())
          (count 0))
      (loop for byte = (read-byte stream nil nil)
            while byte
            do (incf count)
               (when (and limit (> count limit))
                 (error 'attachment-limit-exceeded
                        :reason (format nil "File ~A exceeds the ~D-byte attachment limit."
                                        (namestring path) limit)))
               (push byte octets))
      (let ((result (make-array count :element-type '(unsigned-byte 8)))
            (index 0))
        (dolist (byte (nreverse octets))
          (setf (aref result index) byte)
          (incf index))
        result))))

(defun %write-octets-file (path bytes)
  (let ((temporary (make-pathname
                    :name (format nil ".~A.tmp" (pathname-name path))
                    :type (pathname-type path)
                    :defaults path)))
    (unwind-protect
         (progn
           (with-open-file (stream temporary :direction :output :if-exists :supersede
                                               :if-does-not-exist :create
                                               :element-type '(unsigned-byte 8))
             (loop for byte across bytes do (write-byte byte stream)))
           (rename-file temporary path))
      (when (probe-file temporary)
        (ailh-kernel:with-cleanup-errors-ignored
          (delete-file temporary))))))

(defun %persist-attachment (store attachment)
  (when (attachment-store-directory store)
    (%write-octets-file (%attachment-bytes-path store (attachment-id attachment))
                        (%attachment-bytes attachment))
    (%write-safe-sexp-file
     (%attachment-meta-path store (attachment-id attachment))
     (list :id (attachment-id attachment)
           :kind (attachment-kind attachment)
           :media-type (attachment-media-type attachment)
           :name (attachment-name attachment)
           :size (attachment-size attachment)
           :digest (attachment-digest attachment)
           :metadata (attachment-metadata attachment)))))

(defun %load-attachments (store)
  (when (attachment-store-directory store)
    (let ((directory (uiop:ensure-directory-pathname
                      (attachment-store-directory store))))
      (dolist (meta (uiop:directory-files directory "*.meta"))
        (let ((stored-id (pathname-name meta)))
          (handler-case
              (let* ((plist (%read-safe-sexp-file meta))
                     (id (getf plist :id))
                     (bytes-path (progn
                                   (unless (attachment-id-p id)
                                     (error 'invalid-attachment
                                            :reason "Stored attachment id is invalid."))
                                   (unless (string= id stored-id)
                                     (error 'invalid-attachment
                                            :reason "Stored attachment id does not match metadata filename."))
                                   (%attachment-bytes-path store id)))
                     (bytes (%read-octets-file bytes-path
                                               :limit (max (attachment-store-max-image-bytes store)
                                                           (attachment-store-max-file-bytes store))))
                     (attachment (make-attachment
                                  :id id
                                  :kind (getf plist :kind)
                                  :media-type (getf plist :media-type)
                                  :name (getf plist :name)
                                  :size (getf plist :size)
                                  :digest (getf plist :digest)
                                  :bytes bytes
                                  :metadata (getf plist :metadata))))
                (setf (gethash (attachment-id attachment)
                               (%attachment-store-entries store))
                      attachment)
                (incf (%attachment-store-total-bytes store)
                      (attachment-size attachment)))
            (attachment-corrupt (condition) (error condition))
            (error (condition)
              (error 'attachment-corrupt
                     :locator (format nil "~A~A" +attachment-locator-scheme+ stored-id)
                     :reason (format nil "Stored attachment is corrupt: ~A" condition)))))))))

(defun make-attachment-store (&key directory
                                   (max-files +attachment-max-files+)
                                   (max-image-bytes +attachment-max-image-bytes+)
                                   (max-file-bytes +attachment-max-file-bytes+)
                                   (max-total-bytes +attachment-max-total-bytes+))
  "Create a bounded attachment store.

When DIRECTORY is NIL the store is memory-only; otherwise bytes/meta files are
persisted under DIRECTORY and existing attachments are loaded on creation."
  (let* ((normalized
           (normalize-config-plist
            (default-config-schema-registry) :attachment
            (list :attachment-directory directory
                  :attachment-max-files max-files
                  :attachment-max-image-bytes max-image-bytes
                  :attachment-max-file-bytes max-file-bytes
                  :attachment-max-total-bytes max-total-bytes)
            :error-function
            (lambda (control &rest arguments)
              (error 'invalid-attachment
                     :reason (apply #'format nil control arguments)))))
         (directory (getf normalized :attachment-directory))
         (max-files (getf normalized :attachment-max-files))
         (max-image-bytes (getf normalized :attachment-max-image-bytes))
         (max-file-bytes (getf normalized :attachment-max-file-bytes))
         (max-total-bytes (getf normalized :attachment-max-total-bytes)))
    (let ((canonical
          (when directory
            (handler-case
                (let ((pathname (uiop:ensure-directory-pathname directory)))
                  (ensure-directories-exist pathname)
                  (uiop:ensure-directory-pathname (truename pathname)))
              (error (condition)
                (error 'invalid-attachment
                       :reason (format nil "Invalid attachment directory ~S: ~A"
                                       directory condition)))))))
    (let ((store (make-instance 'attachment-store
                                :directory canonical
                                :max-files max-files
                                :max-image-bytes max-image-bytes
                                :max-file-bytes max-file-bytes
                                :max-total-bytes max-total-bytes)))
      (%load-attachments store)
      store))))

(defun attachment-store-count (store)
  "Return the number of attachments stored in STORE."
  (check-type store attachment-store)
  (%with-attachment-lock (store)
    (hash-table-count (%attachment-store-entries store))))

(defun attachment-store-total-bytes (store)
  "Return the total stored byte count in STORE."
  (check-type store attachment-store)
  (%with-attachment-lock (store)
    (%attachment-store-total-bytes store)))

(defun attachment-store-summary (store)
  "Return a safe summary plist for STORE."
  (check-type store attachment-store)
  (list :directory (and (attachment-store-directory store)
                        (namestring (attachment-store-directory store)))
        :count (attachment-store-count store)
        :total-bytes (attachment-store-total-bytes store)
        :max-files (attachment-store-max-files store)
        :max-image-bytes (attachment-store-max-image-bytes store)
        :max-file-bytes (attachment-store-max-file-bytes store)
        :max-total-bytes (attachment-store-max-total-bytes store)))

(defun %attachment-locator-id (locator-or-attachment)
  (attachment-locator-id locator-or-attachment))

(defun attachment-store-find (store locator-or-attachment)
  "Return the ATTACHMENT for LOCATOR-OR-ATTACHMENT, or NIL."
  (check-type store attachment-store)
  (let ((id (%attachment-locator-id locator-or-attachment)))
    (and (attachment-id-p id)
         (%with-attachment-lock (store)
           (gethash id (%attachment-store-entries store))))))

(defun attachment-store-get-attachment (store locator-or-attachment)
  "Return the ATTACHMENT for LOCATOR-OR-ATTACHMENT or signal ATTACHMENT-NOT-FOUND."
  (or (attachment-store-find store locator-or-attachment)
      (error 'attachment-not-found :locator locator-or-attachment)))

(defun attachment-store-get (store locator-or-attachment)
  "Return a fresh octet vector for LOCATOR-OR-ATTACHMENT or signal ATTACHMENT-NOT-FOUND."
  (attachment-bytes (attachment-store-get-attachment store locator-or-attachment)))

(defun attachment-store-exists-p (store locator-or-attachment)
  "Return true when attachment ID exists in STORE."
  (not (null (attachment-store-find store locator-or-attachment))))

(defun %image-media-type-matches-p (declared detected)
  (or (null declared)
      (null detected)
      (string= (string-downcase declared) (string-downcase detected))))

(defun attachment-store-ingest-bytes (store bytes
                                      &key kind media-type name metadata)
  "Validate, bound, digest, and store octet vector BYTES; return the ATTACHMENT."
  (check-type store attachment-store)
  (%check-octets bytes)
  (let* ((detected (image-media-type-from-bytes bytes))
         (effective-kind (or kind (if detected :image :file)))
         (declared-media (when media-type (string-downcase media-type))))
    (unless (member effective-kind '(:image :file) :test #'eq)
      (error 'invalid-attachment
             :reason (format nil "Attachment kind must be :IMAGE or :FILE, got ~S."
                             effective-kind)))
    (when (and declared-media (not (attachment-media-type-p declared-media)))
      (error 'invalid-attachment
             :reason "Attachment media type must satisfy the content media-type contract."))
    (when (and (eq effective-kind :image)
               (not detected))
      (error 'invalid-attachment
             :reason "Image attachment bytes are not a supported PNG/JPEG/GIF/WebP image."))
    (when (and (eq effective-kind :image)
               (not (supported-image-media-type-p (or declared-media detected))))
      (error 'invalid-attachment
             :reason (format nil "Unsupported image media type ~S." (or declared-media detected))))
    (when (and (eq effective-kind :image)
               (not (%image-media-type-matches-p declared-media detected)))
      (error 'invalid-attachment
             :reason (format nil "Declared image media type ~A does not match bytes (~A)."
                             declared-media detected)))
    (let* ((effective-media
             (or declared-media
                 detected
                 (and name (media-type-from-filename name))
                 "application/octet-stream"))
           (size (length bytes))
           (limit (if (eq effective-kind :image)
                      (attachment-store-max-image-bytes store)
                      (attachment-store-max-file-bytes store)))
           (digest (octet-digest bytes))
           (id (format nil "att-~A" digest)))
      (when (> size limit)
        (error 'attachment-limit-exceeded
               :reason (format nil "Attachment size ~D exceeds the ~D-byte ~A limit."
                               size limit (string-downcase (symbol-name effective-kind)))))
      (when (> size (attachment-store-max-total-bytes store))
        (error 'attachment-limit-exceeded
               :reason (format nil "Attachment size ~D exceeds the ~D-byte total limit."
                               size (attachment-store-max-total-bytes store))))
      (%with-attachment-lock (store)
        (multiple-value-bind (existing present-p)
            (gethash id (%attachment-store-entries store))
          (if present-p
              (progn
                (unless (eq (attachment-kind existing) effective-kind)
                  (error 'invalid-attachment
                         :reason (format nil "Attachment content ~A is already stored with kind ~S."
                                         id (attachment-kind existing))))
                (when (and declared-media
                           (not (string-equal declared-media
                                              (attachment-media-type existing))))
                  (error 'invalid-attachment
                         :reason (format nil "Attachment content ~A media type mismatch (~A vs ~A)."
                                         id declared-media
                                         (attachment-media-type existing))))
                existing)
              (progn
                (when (>= (hash-table-count (%attachment-store-entries store))
                          (attachment-store-max-files store))
                  (error 'attachment-limit-exceeded
                         :reason (format nil "Attachment count limit ~D reached."
                                         (attachment-store-max-files store))))
                (when (> (+ (%attachment-store-total-bytes store) size)
                         (attachment-store-max-total-bytes store))
                  (error 'attachment-limit-exceeded
                         :reason (format nil "Attachment total size would exceed the ~D-byte limit."
                                         (attachment-store-max-total-bytes store))))
                (let ((attachment (make-attachment
                                   :id id
                                   :kind effective-kind
                                   :media-type effective-media
                                   :name name
                                   :size size
                                   :digest digest
                                   :bytes bytes
                                   :metadata metadata)))
                  (%persist-attachment store attachment)
                  (setf (gethash id (%attachment-store-entries store)) attachment)
                  (incf (%attachment-store-total-bytes store) size)
                  attachment))))))))

(defun attachment-store-ingest-file (store path
                                     &key kind media-type (name nil name-supplied-p) metadata)
  "Read a bounded local file into STORE and return the ATTACHMENT."
  (check-type store attachment-store)
  (unless (or (stringp path) (pathnamep path))
    (error 'invalid-attachment
           :reason (format nil "Attachment path must be a string or pathname, got ~S." path)))
  (let* ((pathname (if (pathnamep path)
                       path
                       (merge-pathnames path (uiop:getcwd))))
         (canonical (handler-case (truename pathname)
                      (error ()
                        (error 'invalid-attachment
                               :reason (format nil "Attachment file not found: ~A"
                                               path)))))
         (effective-name (if name-supplied-p
                             name
                             (file-namestring canonical)))
         (prefix-bytes
           (handler-case
               (with-open-file (stream canonical :direction :input
                                                :element-type '(unsigned-byte 8))
                 (unless (or (pathname-name canonical) (pathname-type canonical))
                   (error 'invalid-attachment
                          :reason (format nil "Attachment path is not a file: ~A" canonical)))
                 (let ((count (min 16 (file-length stream)))
                       (result (make-array 16 :element-type '(unsigned-byte 8)
                                              :initial-element 0)))
                   (read-sequence result stream :end count)
                   (subseq result 0 count)))
             (attachment-error (condition) (error condition))
             (error (condition)
               (error 'invalid-attachment
                      :reason (format nil "Could not read attachment file ~A: ~A"
                                      canonical condition)))))
         (detected (image-media-type-from-bytes prefix-bytes))
         (effective-kind (or kind (if detected :image :file)))
         (limit (if (eq effective-kind :image)
                    (attachment-store-max-image-bytes store)
                    (attachment-store-max-file-bytes store)))
         (bytes (handler-case
                    (%read-octets-file canonical :limit limit)
                  (attachment-error (condition) (error condition))
                  (error (condition)
                    (error 'invalid-attachment
                           :reason (format nil "Could not read attachment file ~A: ~A"
                                           canonical condition))))))
    (attachment-store-ingest-bytes store bytes
                                   :kind effective-kind
                                   :media-type media-type
                                   :name effective-name
                                   :metadata metadata)))

(defun attachment-store-clear (store)
  "Remove all attachments from STORE (and its directory when file-backed)."
  (check-type store attachment-store)
  (%with-attachment-lock (store)
    (when (attachment-store-directory store)
      (dolist (suffix '("*.meta" "*.bytes"))
        (dolist (file (uiop:directory-files
                       (uiop:ensure-directory-pathname
                        (attachment-store-directory store))
                       suffix))
          (ailh-kernel:with-cleanup-errors-ignored
       (delete-file file)))))
    (clrhash (%attachment-store-entries store))
    (setf (%attachment-store-total-bytes store) 0))
  store)

;;; Content-block adapters

(defun %attachment-data-string (attachment include-data)
  (when include-data
    (base64-encode-bytes (%attachment-bytes attachment))))

(defun attachment-to-image-block (attachment &key alt-text (include-data t))
  "Create an IMAGE-BLOCK referencing ATTACHMENT with optional inline base64 DATA."
  (check-type attachment attachment)
  (unless (attachment-image-p attachment)
    (error 'invalid-attachment
           :reason "attachment-to-image-block requires an :IMAGE attachment."))
  (make-image-block (attachment-locator attachment)
                    :media-type (attachment-media-type attachment)
                    :alt-text (or alt-text (attachment-name attachment))
                    :data (%attachment-data-string attachment include-data)))

(defun attachment-to-file-block (attachment &key (include-data t))
  "Create a FILE-BLOCK referencing ATTACHMENT with optional inline base64 DATA."
  (check-type attachment attachment)
  (unless (attachment-file-p attachment)
    (error 'invalid-attachment
           :reason "attachment-to-file-block requires a :FILE attachment."))
  (make-file-block (attachment-locator attachment)
                   :media-type (attachment-media-type attachment)
                   :name (attachment-name attachment)
                   :size (attachment-size attachment)
                   :digest (attachment-digest attachment)
                   :data (%attachment-data-string attachment include-data)))