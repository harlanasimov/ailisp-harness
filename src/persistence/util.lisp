(in-package #:ailh-persistence)

(defun persistence-now ()
  "Return the current platform monotonic/real time value."
  (platform-now))

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %proper-list-p (value)
  (handler-case (progn (length value) t)
    (type-error () nil)))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %valid-id-p (value)
  (or (%non-empty-string-p value)
      (and (symbolp value) value)))

(defun %invalid-config (reason)
  (error 'invalid-persistence-config :reason reason))

(defun %invalid-entity (reason)
  (error 'invalid-persistent-entity :reason reason))

(defun %invalid-event (reason)
  (error 'invalid-persistent-event :reason reason))

(defun %persistent-error (condition-type reason)
  (error condition-type :reason reason))

(defun %persistence-fnv1a-64 (string)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for character across string
          do (setf hash
                   (logand mask (logxor hash (char-code character)))
                   hash
                   (logand mask (* hash prime))))
    hash))

(defun persistence-digest (value)
  "Return a deterministic 64-bit FNV-1a hex digest for VALUE."
  (let ((*print-readably* t)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (format nil "~16,'0X" (%persistence-fnv1a-64 (prin1-to-string value)))))

(defun %character-string-copy (string)
  (let ((copy (make-array (length string) :element-type 'character)))
    (loop for index below (length string)
          do (setf (aref copy index) (char string index)))
    copy))

(defun %normalize-digest-form (form)
  (cond
    ((stringp form) (%character-string-copy form))
    ((consp form)
     (cons (%normalize-digest-form (car form))
           (%normalize-digest-form (cdr form))))
    (t form)))

(defun %path-digest (value)
  "Return a string-representation-independent digest for file path keys."
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*print-length* nil)
          (*print-level* nil))
      (format nil "~16,'0X"
              (%persistence-fnv1a-64
               (prin1-to-string (%normalize-digest-form value)))))))

(defun %canonical-directory (directory description)
  (unless (or (stringp directory) (pathnamep directory))
    (%invalid-config (format nil "~A must be a string or pathname, got ~S."
                             description directory)))
  (handler-case
      (let* ((path (uiop:ensure-directory-pathname directory))
             (probe (probe-file path)))
        (unless (eq :absolute (first (pathname-directory path)))
          (%invalid-config (format nil "~A must be absolute: ~S" description directory)))
        (if probe
            (progn
              (when (pathname-name probe)
                (%invalid-config (format nil "~A path is not a directory: ~S"
                                         description directory)))
              (uiop:ensure-directory-pathname (truename probe)))
            (progn
              (ensure-directories-exist path)
              (uiop:ensure-directory-pathname path))))
    (invalid-persistence-config (condition) (error condition))
    (error (condition)
      (%invalid-config (format nil "Invalid ~A ~S: ~A" description directory condition)))))

(defun %atomic-write-sexp (pathname form)
  (let* ((temporary
           (make-pathname :name (format nil ".~A.tmp" (pathname-name pathname))
                          :defaults pathname)))
    (ensure-directories-exist pathname)
    (unwind-protect
         (progn
           (with-open-file (stream temporary
                                   :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
             (let ((*print-readably* t)
                   (*print-pretty* nil)
                   (*print-circle* nil))
               (prin1 form stream)
               (terpri stream))
             (finish-output stream))
           (uiop:rename-file-overwriting-target temporary pathname)
           (handler-case (platform-sync-file (current-platform) pathname)
             (error () nil))
           pathname)
      (when (probe-file temporary)
        (ailh-kernel:with-cleanup-errors-ignored
       (delete-file temporary))))))

(defun %read-sexp-file (pathname)
  (handler-case
      (with-open-file (stream pathname :direction :input :external-format :utf-8)
        (let ((*read-eval* nil)
              (*package* (find-package '#:ailh-persistence))
              (*readtable* (copy-readtable nil))
              (eof (gensym "EOF")))
          (let ((form (read stream nil eof)))
            (when (eq form eof)
              (error 'persistence-error :reason (format nil "Empty persistence file ~A." pathname)))
            (let ((trailing (read stream nil eof)))
              (unless (eq trailing eof)
                (error 'persistence-error
                       :reason (format nil "Trailing data in persistence file ~A." pathname))))
            form)))
    (persistence-error (condition) (error condition))
    (error (condition)
      (error 'persistence-error
             :reason (format nil "Could not read persistence file ~A: ~A"
                             pathname condition)))))

(defun %sexp-files (directory)
  (let ((probe (probe-file directory)))
    (if (and probe (null (pathname-name probe)))
        (sort (directory (merge-pathnames "*.sexp" (uiop:ensure-directory-pathname directory)))
              #'string< :key #'namestring)
        nil)))

(defun %digest-file-pathname (directory value)
  (merge-pathnames (format nil "~A.sexp" (string-downcase (%path-digest value)))
                   (uiop:ensure-directory-pathname directory)))

(defun %legacy-digest-file-pathname (directory value)
  (merge-pathnames (format nil "~A.sexp" (string-downcase (persistence-digest value)))
                   (uiop:ensure-directory-pathname directory)))

(defun %resolve-digest-file-pathname (directory value)
  (let ((canonical (%digest-file-pathname directory value)))
    (cond
      ((probe-file canonical) canonical)
      ((string= (%path-digest value) (persistence-digest value)) canonical)
      (t
       (let ((legacy (%legacy-digest-file-pathname directory value)))
         (if (probe-file legacy) legacy canonical))))))

(defun %thread-lock (name)
  (make-lock :name name))
