(in-package #:lisp-harness.builtins)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(defun %builtin-error (format-control &rest arguments)
  (error 'builtin-tool-error
         :reason (apply #'format nil format-control arguments)))

(defun %utf8-char-width (character)
  (let ((code (char-code character)))
    (cond ((< code 128) 1)
          ((< code 2048) 2)
          ((< code 65536) 3)
          (t 4))))

(defun %utf8-octet-length (text)
  (loop for character across text sum (%utf8-char-width character)))

(defun %truncate-utf8 (text max-bytes)
  "Return (values prefix truncated-p) bounded by MAX-BYTES of UTF-8."
  (when (and (integerp max-bytes) (minusp max-bytes))
    (%builtin-error "Byte limit must be non-negative, got ~S." max-bytes))
  (if (or (null max-bytes) (<= (%utf8-octet-length text) max-bytes))
      (values text nil)
      (let ((prefix
              (with-output-to-string (output)
                (let ((used 0))
                  (loop for character across text
                        for width = (%utf8-char-width character)
                        do (if (> (+ used width) max-bytes)
                               (return)
                               (progn
                                 (write-char character output)
                                 (incf used))))))))
        (values prefix t))))

(defun %join-lines (lines)
  (with-output-to-string (output)
    (loop for line in lines
          for first = t then nil
          do (unless first (write-char #\Newline output))
             (write-string line output))))

(defun %split-path-parts (path)
  (remove "" (uiop:split-string path :separator '(#\/)) :test #'string=))

(defun %normalize-absolute-path-string (path workspace-directory)
  "Resolve PATH against WORKSPACE-DIRECTORY and normalize lexical components."
  (unless (or (stringp path) (pathnamep path))
    (%builtin-error "Path must be a string or pathname, got ~S." path))
  (let* ((text (if (pathnamep path) (namestring path) path))
         (base (namestring (uiop:ensure-directory-pathname workspace-directory)))
         (combined (if (and (plusp (length text)) (char= (char text 0) #\/))
                       text
                       (concatenate 'string
                                    (string-right-trim "/" base)
                                    "/" text))))
    (when (position #\Null combined)
      (%builtin-error "Path must not contain NUL characters."))
    (when (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
      (%builtin-error "Path must not be empty."))
    (let ((parts '()))
      (dolist (part (uiop:split-string combined :separator '(#\/)))
        (cond
          ((or (string= part "") (string= part ".")) nil)
          ((string= part "..")
           (if parts
               (pop parts)
               (%builtin-error "Path escapes the filesystem root.")))
          (t (push part parts))))
      (when (null parts)
        (%builtin-error "Path must name a file or directory."))
      (format nil "/~{~A~^/~}" (nreverse parts)))))

(defun %effective-workspace-directory (workspace-directory execution-context)
  (if (functionp workspace-directory)
      (funcall workspace-directory execution-context)
      workspace-directory))

(defun %resolve-workspace-path (workspace-directory path)
  (pathname (%normalize-absolute-path-string path workspace-directory)))

(defun %path-string-directory-p (path-string)
  (let* ((parts (%split-path-parts path-string))
         (parent (make-pathname :directory
                                (append '(:absolute)
                                        (butlast parts))
                                :name nil :type nil)))
    (uiop:ensure-directory-pathname parent)))

(defun %path-existing-directory-p (path)
  (handler-case
      (let ((probe (probe-file path)))
        (and probe (null (pathname-name (truename probe)))))
    (error () nil)))

(defun %ensure-parent-directories (execution-context path-string create-p)
  (when create-p
    (let* ((parts (%split-path-parts path-string))
           (parent-parts (butlast parts))
           (index (length parent-parts))
           (existing nil))
      (loop while (>= index 0)
            do (let ((candidate (if (zerop index)
                                    (make-pathname :directory '(:absolute)
                                                   :name nil :type nil)
                                    (make-pathname
                                     :directory (append '(:absolute)
                                                        (subseq parent-parts 0 index))
                                     :name nil :type nil))))
                 (when (%path-existing-directory-p candidate)
                   (setf existing candidate)
                   (return)))
               (decf index))
      (unless existing
        (%builtin-error "No existing parent directory for ~A." path-string))
      (let ((canonical-existing
              (authorize-tool-path execution-context existing :write)))
        (when (< index (length parent-parts))
          (let ((target-directory
                  (uiop:ensure-directory-pathname
                   (format nil "~A/~{~A~^/~}/"
                           (string-right-trim "/" (namestring canonical-existing))
                           (subseq parent-parts index)))))
            (handler-case
                (ensure-directories-exist target-directory)
              (error (condition)
                (%builtin-error "Could not create parent directory for ~A: ~A"
                                path-string condition))))))))
  path-string)

(defun %read-bounded-file (path &key start-line max-lines max-bytes)
  "Read PATH as UTF-8 starting at START-LINE (1-based), bounded by lines/bytes.

Returns (values text truncated-p)."
  (let ((line 1)
        (line-count 0)
        (byte-count 0)
        (truncated nil)
        (eof nil))
    (handler-case
        (with-open-file (stream path :direction :input :external-format :utf-8)
          (let ((text
                  (with-output-to-string (output)
                    (loop while (and (not eof) (< line start-line))
                          do (let ((character (read-char stream nil nil)))
                               (cond
                                 ((null character) (setf eof t))
                                 ((char= character #\Newline) (incf line)))))
                    (loop while (and (not eof)
                                     (or (null max-lines) (< line-count max-lines)))
                          do (let ((character (read-char stream nil nil)))
                               (cond
                                 ((null character) (setf eof t))
                                 (t
                                  (let ((width (%utf8-char-width character)))
                                    (if (and max-bytes
                                             (> (+ byte-count width) max-bytes))
                                        (setf truncated t eof t)
                                        (progn
                                          (write-char character output)
                                          (incf byte-count width)
                                          (when (char= character #\Newline)
                                            (incf line-count)))))))))
                    (when (and (not eof) (not truncated))
                      (let ((character (read-char stream nil nil)))
                        (when character (setf truncated t)))))))
            (values text truncated)))
      (error (condition)
        (%builtin-error "Could not read ~A: ~A" (namestring path) condition)))))

(defun %count-occurrences (text needle)
  (let ((start 0) (count 0) (needle-length (length needle)))
    (loop
      (let ((position (search needle text :start2 start)))
        (unless position (return count))
        (incf count)
        (setf start (+ position needle-length))))))

(defun %replace-occurrences (text needle replacement replace-all)
  (when (zerop (length needle))
    (%builtin-error "Replacement text must not be empty."))
  (let ((count (%count-occurrences text needle)))
    (when (zerop count)
      (%builtin-error "Text to replace was not found."))
    (when (and (> count 1) (not replace-all))
      (%builtin-error "Found ~D matches; set :REPLACE-ALL to T or provide more context." count))
    (let ((result
            (with-output-to-string (output)
              (let ((start 0) (needle-length (length needle)))
                (loop
                  (let ((position (search needle text :start2 start)))
                    (unless position
                      (write-string text output :start start)
                      (return))
                    (write-string text output :start start :end position)
                    (write-string replacement output)
                    (setf start (+ position needle-length))
                    (unless replace-all
                      (write-string text output :start start)
                      (return))))))))
      (values result count))))

;;; Simple glob and regex matching

(defun %segment-match-p (pattern text)
  (labels ((walk (pindex tindex)
             (cond
               ((= pindex (length pattern)) (= tindex (length text)))
               ((char= (char pattern pindex) #\*)
                (or (walk (1+ pindex) tindex)
                    (and (< tindex (length text)) (walk pindex (1+ tindex)))))
               ((= tindex (length text)) nil)
               ((or (char= (char pattern pindex) #\?)
                    (char= (char pattern pindex) (char text tindex)))
                (walk (1+ pindex) (1+ tindex)))
               (t nil))))
    (walk 0 0)))

(defun %glob-segments-match-p (pattern-segments path-segments)
  (cond
    ((null pattern-segments) (null path-segments))
    ((string= (first pattern-segments) "**")
     (or (%glob-segments-match-p (rest pattern-segments) path-segments)
         (and path-segments
              (%glob-segments-match-p pattern-segments (rest path-segments)))))
    ((null path-segments) nil)
    ((%segment-match-p (first pattern-segments) (first path-segments))
     (%glob-segments-match-p (rest pattern-segments) (rest path-segments)))
    (t nil)))

(defun %strip-dot-slash-prefix (text)
  (loop while (uiop:string-prefix-p "./" text)
        do (setf text (subseq text 2)))
  text)

(defun %glob-match-p (pattern path)
  (let ((cleaned-pattern (%strip-dot-slash-prefix pattern))
        (cleaned-path (%strip-dot-slash-prefix path)))
    (%glob-segments-match-p (%split-path-parts cleaned-pattern)
                            (%split-path-parts cleaned-path))))

(defun %regex-atom-parse (pattern index)
  "Parse one regex atom at INDEX. Return (values atom next-index) or NIL."
  (when (>= index (length pattern))
    (return-from %regex-atom-parse nil))
  (let ((character (char pattern index)))
    (cond
      ((char= character #\.)
       (values :any (1+ index)))
      ((char= character #\\)
       (when (>= (1+ index) (length pattern))
         (%builtin-error "Regex ends with a dangling escape."))
       (values (list :literal (char pattern (1+ index))) (+ index 2)))
      ((char= character #\[)
       (let ((cursor (1+ index))
             (negated nil)
             (items '())
             (closed nil))
         (when (and (< cursor (length pattern))
                    (char= (char pattern cursor) #\^))
           (setf negated t cursor (1+ cursor)))
         (loop while (< cursor (length pattern))
               do (let ((item (char pattern cursor)))
                    (cond
                      ((char= item #\])
                       (setf closed t)
                       (incf cursor)
                       (return))
                      ((and (< (+ cursor 2) (length pattern))
                            (char= (char pattern (+ cursor 1)) #\-)
                            (char/= (char pattern (+ cursor 2)) #\]))
                       (push (list :range item (char pattern (+ cursor 2))) items)
                       (incf cursor 3))
                      (t
                       (push (list :literal item) items)
                       (incf cursor)))))
         (unless closed
           (%builtin-error "Regex character class is not closed."))
         (values (list :class negated (nreverse items)) cursor)))
      ((or (char= character #\*)
           (char= character #\+)
           (char= character #\?))
       (%builtin-error "Regex quantifier has no preceding atom."))
      (t
       (values (list :literal character) (1+ index))))))

(defun %regex-atom-match-end (atom text start ignore-case)
  (when (>= start (length text))
    (return-from %regex-atom-match-end nil))
  (let ((character (char text start)))
    (flet ((same-char-p (left right)
             (if ignore-case (char-equal left right) (char= left right))))
      (flet ((item-match-p (item)
               (ecase (first item)
                 (:literal (same-char-p (second item) character))
                 (:range (let ((code (char-code character))
                               (low (char-code (second item)))
                               (high (char-code (third item))))
                           (and (<= low code) (<= code high)))))))
        (cond
          ((eq atom :any) (1+ start))
          ((eq (first atom) :literal)
           (and (same-char-p (second atom) character) (1+ start)))
          ((eq (first atom) :class)
           (let ((matched (some #'item-match-p (third atom))))
             (when (if (second atom) (not matched) matched)
               (1+ start))))
          (t nil))))))

(defun %regex-match-from (pattern text pindex sindex ignore-case)
  (cond
    ((>= pindex (length pattern)) sindex)
    ((and (char= (char pattern pindex) #\$)
          (= (1+ pindex) (length pattern)))
     (when (= sindex (length text)) sindex))
    ((and (char= (char pattern pindex) #\^) (= pindex 0))
     (when (zerop sindex)
       (%regex-match-from pattern text 1 sindex ignore-case)))
    (t
     (multiple-value-bind (atom next-index)
         (%regex-atom-parse pattern pindex)
       (unless atom (return-from %regex-match-from nil))
       (let ((quantifier
               (and (< next-index (length pattern))
                    (member (char pattern next-index) '(#\* #\+ #\?)))))
         (cond
           ((null quantifier)
            (let ((next-si (%regex-atom-match-end atom text sindex ignore-case)))
              (and next-si
                   (%regex-match-from pattern text next-index next-si ignore-case))))
           (t
            (let ((rest-index (1+ next-index))
                  (quantifier-char (char pattern next-index)))
              (if (char= quantifier-char #\?)
                  (or (let ((next-si (%regex-atom-match-end atom text sindex ignore-case)))
                        (and next-si
                             (%regex-match-from pattern text rest-index next-si ignore-case)))
                      (%regex-match-from pattern text rest-index sindex ignore-case))
                  (let ((positions '()) (cursor sindex))
                    (loop while (< cursor (length text))
                          do (let ((next (%regex-atom-match-end atom text cursor ignore-case)))
                               (if next
                                   (progn (push next positions) (setf cursor next))
                                   (return))))
                    (when (and (char= quantifier-char #\+) (null positions))
                      (return-from %regex-match-from nil))
                    (let ((candidates (if (char= quantifier-char #\+)
                                          (nreverse positions)
                                          (cons sindex (nreverse positions)))))
                      (loop for next-si in candidates
                            thereis (%regex-match-from pattern text rest-index
                                                       next-si ignore-case)))))))))))))

(defun %regex-match-p (pattern text &key ignore-case)
  (let ((pattern (if ignore-case (string-downcase pattern) pattern))
        (text (if ignore-case (string-downcase text) text)))
    (if (and (plusp (length pattern)) (char= (char pattern 0) #\^))
        (not (null (%regex-match-from pattern text 0 0 ignore-case)))
        (loop for start from 0 to (length text)
              thereis (%regex-match-from pattern text 0 start ignore-case)))))

;;; Safe directory traversal

#+sbcl
(defun %path-lstat-kind (path)
  (handler-case
      (let* ((name (namestring path))
             (trimmed (if (and (> (length name) 1)
                               (char= (char name (1- (length name))) #\/))
                          (subseq name 0 (1- (length name)))
                          name))
             (stat (sb-posix:lstat trimmed))
             (mode (sb-posix:stat-mode stat)))
        (cond ((sb-posix:s-isdir mode) :dir)
              ((sb-posix:s-islnk mode) :symlink)
              ((sb-posix:s-isreg mode) :regular)
              (t :other)))
    (error () :other)))

#+sbcl
(defun %directory-entries (directory)
  (handler-case
      (let ((entries '()))
        (dolist (path (uiop:directory-files directory))
          (when (eq (%path-lstat-kind path) :regular)
            (push (list :name (file-namestring path)
                        :path path
                        :kind :regular)
                  entries)))
        (dolist (path (uiop:subdirectories directory))
          (when (eq (%path-lstat-kind path) :dir)
            (push (list :name (car (last (pathname-directory path)))
                        :path (uiop:ensure-directory-pathname path)
                        :kind :dir)
                  entries)))
        (sort entries #'string< :key (lambda (entry) (getf entry :name))))
    (error () nil)))

#-sbcl
(defun %directory-entries (directory)
  (handler-case
      (let ((entries '()))
        (dolist (path (uiop:directory-files directory))
          (push (list :name (file-namestring path) :path path :kind :regular) entries))
        (dolist (path (uiop:subdirectories directory))
          (push (list :name (car (last (pathname-directory path)))
                      :path path :kind :dir)
                entries))
        (sort entries #'string< :key (lambda (entry) (getf entry :name))))
    (error () nil)))

(defun %collect-regular-files (root &key max-files max-depth)
  (let ((files '())
        (count 0)
        (truncated nil)
        (depth-limit (or max-depth 64)))
    (labels ((walk (directory depth)
               (when truncated (return-from walk nil))
               (when (> depth depth-limit)
                 (setf truncated t)
                 (return-from walk nil))
               (dolist (entry (%directory-entries directory))
                 (when truncated (return-from walk nil))
                 (case (getf entry :kind)
                   (:dir (walk (getf entry :path) (1+ depth)))
                   (:regular
                    (if (and max-files (>= count max-files))
                        (setf truncated t)
                        (progn
                          (incf count)
                          (push (getf entry :path) files))))
                   (otherwise nil)))))
      (walk root 0))
    (values (nreverse files) truncated)))

(defun %relative-path-string (base file)
  (let* ((base-string (namestring (uiop:ensure-directory-pathname base)))
         (file-string (namestring file)))
    (if (uiop:string-prefix-p base-string file-string)
        (subseq file-string (length base-string))
        file-string)))

(defun %file-binary-p (path)
  (handler-case
      (with-open-file (stream path :direction :input
                                   :element-type '(unsigned-byte 8))
        (let* ((buffer (make-array 1024 :element-type '(unsigned-byte 8)))
               (count (read-sequence buffer stream)))
          (loop for index below count
                thereis (zerop (aref buffer index)))))
    (error () t)))

(defun %normalize-environment-argument (value)
  (cond
    ((null value) nil)
    ((not (listp value))
     (%builtin-error "Environment must be an object/plist or alist, got ~S." value))
    (t
     (labels ((normalize-key (key)
              (let ((name (cond
                            ((keywordp key) (symbol-name key))
                            ((stringp key) key)
                            ((symbolp key) (symbol-name key))
                            (t nil))))
                (unless (and name (plusp (length name))
                             (every (lambda (character)
                                      (or (alphanumericp character)
                                          (member character '(#\_ #\-) :test #'char=)))
                                    name))
                  (%builtin-error "Invalid environment variable name ~S." key))
                (intern (string-upcase name) :keyword)))
            (normalize-entry (key value)
              (unless (and (stringp value) (not (position #\Null value)))
                (%builtin-error "Environment value for ~S must be a string without NUL." key))
              (cons (normalize-key key) value)))
       (cond
         ((and value (every #'consp value))
          (mapcar (lambda (entry)
                    (unless (and (consp entry) (stringp (cdr entry)))
                      (%builtin-error "Invalid environment entry ~S." entry))
                    (normalize-entry (car entry) (cdr entry)))
                  value))
         ((evenp (length value))
          (loop for (key val) on value by #'cddr
                collect (normalize-entry key val)))
         (t
          (%builtin-error "Environment must be an object/plist or alist, got ~S." value)))))))
