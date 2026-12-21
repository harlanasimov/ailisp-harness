(in-package #:lisp-harness.context)

(defun %proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %plist-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %canonical-sexp-string (form)
  (let ((*print-readably* t)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (prin1-to-string form)))

(defun %fnv1a-64 (string)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for character across string
          do (setf hash
                   (logand mask (logxor hash (char-code character)))
                   hash
                   (logand mask (* hash prime))))
    hash))

(defun %context-digest (form)
  "Return a deterministic 16-character hexadecimal digest for FORM."
  (format nil "~16,'0X" (%fnv1a-64 (%canonical-sexp-string form))))

(defun %utf8-octet-length (string)
  #+sbcl
  (length (sb-ext:string-to-octets string :external-format :utf-8))
  #-sbcl
  (length string))

(defun %utf8-octets (string)
  #+sbcl
  (sb-ext:string-to-octets string :external-format :utf-8)
  #-sbcl
  (map '(vector (unsigned-byte 8)) #'char-code string))

(defun %octets->string (octets)
  #+sbcl
  (sb-ext:octets-to-string octets :external-format :utf-8)
  #-sbcl
  (map 'string #'code-char octets))

(defun %truncate-utf8-string (string max-bytes)
  (let ((total 0)
        (end 0)
        (length (length string)))
    (loop while (< end length)
          for next = (%utf8-octet-length (subseq string end (1+ end)))
          while (<= (+ total next) max-bytes)
          do (incf total next)
             (incf end))
    (values (subseq string 0 end) (< end length))))

(defun %string-prefix-p (prefix string)
  (and (<= (length prefix) (length string))
       (string= prefix string :end1 (length prefix) :end2 (length prefix))))

(defun %canonical-directory (directory description)
  (unless directory
    (error 'invalid-content-store
           :reason (format nil "~A requires a directory path." description)))
  (handler-case
      (let ((truename (truename directory)))
        (unless (uiop:directory-pathname-p truename)
          (error 'invalid-content-store
                 :reason (format nil "~A ~S is not a directory." description directory)))
        (uiop:ensure-directory-pathname truename))
    (context-governance-error (condition) (error condition))
    (error (condition)
      (error 'invalid-content-store
             :reason (format nil "Could not resolve ~A ~S: ~A"
                             description directory condition)))))

(defun %pathname-inside-root-p (path root)
  (let ((path-string (namestring (truename path)))
        (root-string (namestring (uiop:ensure-directory-pathname (truename root)))))
    (%string-prefix-p root-string path-string)))
