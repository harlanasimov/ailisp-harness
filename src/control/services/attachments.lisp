(in-package #:ailh-services)

;;; Bounded workspace text attachments and @file completion

(defparameter +cli-attachment-max-files+ 4)
(defparameter +cli-attachment-max-bytes-per-file+ 65536)
(defparameter +cli-attachment-max-total-bytes+ 131072)
(defparameter +cli-completion-max-entries+ 500)
(defparameter +cli-completion-max-depth+ 4)

(defun %cli-canonical-directory (path description)
  (handler-case
      (uiop:ensure-directory-pathname (truename path))
    (error ()
      (error 'invalid-cli-arguments
             :reason (format nil "~A ~S is not an accessible directory." description path)))))

(defun cli-attachment-roots (config)
  "Return canonical allowed attachment roots (workspace root plus additional roots)."
  (let ((roots (list (runtime-config-workspace-root config))))
    (dolist (root (runtime-config-additional-roots config))
      (pushnew root roots :test #'equal))
    (mapcar (lambda (root)
              (%cli-canonical-directory root "Attachment root"))
            roots)))

(defun %cli-pathname-inside-p (candidate root)
  (let ((candidate-name (namestring candidate))
        (root-name (namestring root)))
    (and (>= (length candidate-name) (length root-name))
         (string= root-name candidate-name
                  :end1 (length root-name)
                  :end2 (length root-name)))))

(defun %cli-path-inside-any-root-p (path roots)
  (some (lambda (root) (%cli-pathname-inside-p path root)) roots))

(defun %cli-read-text-attachment (path)
  (handler-case
      (let ((bytes 0)
            (binary-p nil)
            (octets '()))
        (with-open-file (stream path :direction :input
                                     :element-type '(unsigned-byte 8))
          (loop for byte = (read-byte stream nil nil)
                while byte
                do (incf bytes)
                   (when (> bytes +cli-attachment-max-bytes-per-file+)
                     (error 'invalid-cli-arguments
                            :reason (format nil "Attachment ~A exceeds the ~D-byte per-file limit."
                                            (namestring path)
                                            +cli-attachment-max-bytes-per-file+)))
                   (when (zerop byte) (setf binary-p t))
                   (push byte octets)))
        (when binary-p
          (error 'invalid-cli-arguments
                 :reason (format nil "Attachment ~A appears to be binary (contains NUL bytes)."
                                 (namestring path))))
        (let* ((vector (make-array bytes :element-type '(unsigned-byte 8)))
               (index 0))
          (dolist (byte (nreverse octets))
            (setf (aref vector index) byte)
            (incf index))
          (handler-case
              #+sbcl (sb-ext:octets-to-string vector :external-format :utf-8)
              #-sbcl (uiop:read-file-string path :external-format :utf-8)
            (error ()
              (error 'invalid-cli-arguments
                     :reason (format nil "Attachment ~A is not valid UTF-8 text."
                                     (namestring path)))))))
    (invalid-cli-arguments (condition) (error condition))
    (error (condition)
      (error 'invalid-cli-arguments
             :reason (format nil "Could not read attachment ~A: ~A"
                             (namestring path) condition)))))

(defun %cli-resolve-attachment-path (path config roots)
  (unless (and (stringp path) (plusp (length path)))
    (error 'invalid-cli-arguments :reason "Attachment path must be a non-empty string."))
  (let* ((workspace-directory (runtime-config-workspace-directory config))
         (raw (if (eq :absolute (first (pathname-directory (pathname path))))
                  (pathname path)
                  (merge-pathnames path workspace-directory)))
         (true (handler-case (truename raw)
                 (error ()
                   (error 'invalid-cli-arguments
                          :reason (format nil "Attachment file not found: ~A" path)))))
         (canonical (truename true)))
    (when (uiop:directory-pathname-p canonical)
      (error 'invalid-cli-arguments
             :reason (format nil "Attachment ~A is a directory, not a text file." path)))
    (unless (%cli-path-inside-any-root-p canonical roots)
      (error 'invalid-cli-arguments
             :reason (format nil "Attachment ~A is outside allowed workspace roots." path)))
    canonical))

(defun %cli-attachment-record (path text source roots)
  (list :path (namestring path)
        :name (file-namestring path)
        :display-path (enough-namestring path (first roots))
        :bytes (length text)
        :source source
        :content text))

(defun %cli-prompt-tokens (text)
  (let ((tokens '())
        (start nil))
    (loop for index from 0 below (length text)
          for char = (char text index)
          do (if (member char '(#\Space #\Tab #\Newline #\Return))
                 (when start
                   (push (subseq text start index) tokens)
                   (setf start nil))
                 (unless start (setf start index))))
    (when start
      (push (subseq text start) tokens))
    (nreverse tokens)))

(defun cli-ingest-attachments (prompt explicit-paths config)
  "Ingest repeatable EXPLICIT-PATHS and inline @file tokens from PROMPT.

Returns (values updated-prompt attachments). Text is bounded to 4 files, 64 KiB
per file, and 128 KiB total. Paths must stay inside workspace/additional roots.
Binary, NUL-containing, invalid-UTF-8, and oversized files are rejected."
  (let* ((roots (cli-attachment-roots config))
         (seen (make-hash-table :test #'equal))
         (attachments '())
         (total-bytes 0)
         (requests '()))
    (dolist (path explicit-paths)
      (push (cons path :flag) requests))
    (let ((inline '()))
      (dolist (token (%cli-prompt-tokens (or prompt "")))
        (when (and (> (length token) 1)
                   (char= (char token 0) #\@))
          (push (cons (subseq token 1) :inline) inline)))
      (dolist (entry (nreverse inline))
        (push entry requests)))
    (dolist (entry (nreverse requests))
      (let* ((raw-path (car entry))
             (source (cdr entry))
             (canonical (%cli-resolve-attachment-path raw-path config roots))
             (key (namestring canonical)))
        (unless (gethash key seen)
          (setf (gethash key seen) t)
          (when (>= (length attachments) +cli-attachment-max-files+)
            (error 'invalid-cli-arguments
                   :reason (format nil "At most ~D attachments are allowed."
                                   +cli-attachment-max-files+)))
          (let ((text (%cli-read-text-attachment canonical)))
            (incf total-bytes (length text))
            (when (> total-bytes +cli-attachment-max-total-bytes+)
              (error 'invalid-cli-arguments
                     :reason (format nil "Attachments exceed the ~D-byte total limit."
                                     +cli-attachment-max-total-bytes+)))
            (push (%cli-attachment-record canonical text source roots)
                  attachments)))))
    (let ((ordered (nreverse attachments)))
      (values (cli-annotate-prompt-with-attachments prompt ordered)
              ordered))))

(defun cli-annotate-prompt-with-attachments (prompt attachments)
  "Return PROMPT annotated with bounded attachment text blocks."
  (if (null attachments)
      prompt
      (with-output-to-string (stream)
        (write-string (or prompt "") stream)
        (write-string (format nil "~%~%Attached files:~%") stream)
        (dolist (attachment attachments)
          (format stream "--- file: ~A (~D bytes) ---~%~A~%--- end file ---~%"
                  (getf attachment :display-path)
                  (getf attachment :bytes)
                  (getf attachment :content))))))

(defun cli-attachment-event-data (attachments)
  "Return safe event data for ingested ATTACHMENTS."
  (mapcar (lambda (attachment)
            (append (list :name (getf attachment :name)
                          :path (or (getf attachment :display-path)
                                    (getf attachment :path))
                          :bytes (getf attachment :bytes)
                          :source (getf attachment :source))
                    (when (getf attachment :kind)
                      (list :kind (getf attachment :kind)
                            :media-type (getf attachment :media-type)
                            :attachment-id (getf attachment :attachment-id)
                            :locator (getf attachment :locator)))))
          attachments))

(defun %cli-relative-display-path (path root)
  (substitute #\/ #\\ (enough-namestring path root)))

(defun %cli-directory-entries (directory root depth remaining)
  (when (and (> depth 0) (plusp remaining))
    (handler-case
        (let ((files (uiop:directory-files directory))
              (subdirs (uiop:subdirectories directory))
              (result '())
              (left remaining))
          (dolist (file files)
            (when (plusp left)
              (let ((canonical (handler-case (truename file) (error () nil))))
                (when (and canonical
                           (not (uiop:directory-pathname-p canonical))
                           (%cli-pathname-inside-p canonical root)
                           (not (uiop:string-prefix-p "."
                                                      (file-namestring canonical))))
                  (push canonical result)
                  (decf left)))))
          (dolist (subdir subdirs)
            (when (plusp left)
              (let ((canonical (handler-case (truename subdir) (error () nil))))
                (when (and canonical
                           (uiop:directory-pathname-p canonical)
                           (%cli-pathname-inside-p canonical root)
                           (let ((leaf (car (last (pathname-directory canonical)))))
                             (or (not (stringp leaf))
                                 (not (uiop:string-prefix-p "." leaf)))))
                  (let ((child (%cli-directory-entries canonical root (1- depth) left)))
                    (dolist (item child)
                      (when (plusp left)
                        (push item result)
                        (decf left))))))))
          result)
      (error () nil))))

(defun cli-attachment-complete (input &key workspace-root)
  "Return deterministic @file completions for INPUT under WORKSPACE-ROOT."
  (let ((text (or input "")))
    (when (and workspace-root
               (plusp (length text))
               (char= (char text 0) #\@)
               (not (find #\Space text)))
      (let* ((prefix (string-downcase (subseq text 1)))
             (root (handler-case (truename (%cli-canonical-directory
                                            workspace-root "Workspace root"))
                     (error () nil)))
             (entries (when root
                        (%cli-directory-entries root root
                                                +cli-completion-max-depth+
                                                +cli-completion-max-entries+))))
        (let ((names (mapcar (lambda (path)
                               (concatenate 'string "@"
                                            (%cli-relative-display-path path root)))
                             (remove-if-not
                              (lambda (path)
                                (let ((display (string-downcase
                                                (%cli-relative-display-path path root))))
                                  (uiop:string-prefix-p prefix display)))
                              entries))))
          (sort (remove-duplicates names :test #'string=) #'string<))))))

;;; Multimodal image/file attachments

(defun cli-multimodal-attachment-record (attachment canonical source roots)
  "Build a safe CLI attachment record from parsed multimodal input."
  (list :name (or (attachment-name attachment) (file-namestring canonical))
        :path (enough-namestring canonical (first roots))
        :bytes (attachment-size attachment)
        :source source
        :kind (attachment-kind attachment)
        :attachment-id (attachment-id attachment)
        :locator (attachment-locator attachment)
        :media-type (attachment-media-type attachment)))

(defun cli-ingest-media-attachments (store image-paths file-paths config)
  "Ingest bounded IMAGE-PATHS and FILE-PATHS into attachment STORE.

Returns (values content-blocks records). Paths must stay inside workspace/
additional roots; images are validated as PNG/JPEG/GIF/WebP and all bounds are
enforced by the attachment store. Duplicate paths/content are deduplicated."
  (let* ((roots (cli-attachment-roots config))
         (seen-paths (make-hash-table :test #'equal))
         (seen-ids (make-hash-table :test #'equal))
         (blocks '())
         (records '()))
    (flet ((ingest (raw-path kind source)
             (let* ((canonical (%cli-resolve-attachment-path raw-path config roots))
                    (path-key (namestring canonical)))
               (unless (gethash path-key seen-paths)
                 (setf (gethash path-key seen-paths) t)
                 (handler-case
                     (let* ((attachment
                              (attachment-store-ingest-file
                               store canonical
                               :kind kind
                               :name (file-namestring canonical)))
                            (id (attachment-id attachment)))
                       (unless (gethash id seen-ids)
                         (setf (gethash id seen-ids) t)
                         (push (if (eq kind :image)
                                   (attachment-to-image-block attachment :include-data t)
                                   (attachment-to-file-block attachment :include-data t))
                               blocks)
                         (push (cli-multimodal-attachment-record
                                attachment canonical source roots)
                               records)))
                   (attachment-error (condition)
                     (error 'invalid-cli-arguments
                            :reason (format nil "Attachment ~A rejected: ~A"
                                            raw-path condition)))
                   (error (condition)
                     (error 'invalid-cli-arguments
                            :reason (format nil "Could not read attachment ~A: ~A"
                                            raw-path condition))))))))
      (dolist (path image-paths)
        (ingest path :image :image-flag))
      (dolist (path file-paths)
        (ingest path :file :file-flag)))
    (values (nreverse blocks) (nreverse records))))
