(in-package #:lisp-harness.builtins)

(defparameter +builtin-max-read-bytes+ 1048576)
(defparameter +builtin-max-write-bytes+ (* 10 1024 1024))
(defparameter +builtin-max-edit-bytes+ (* 5 1024 1024))
(defparameter +builtin-max-walk-files+ 10000)

(defun %tool-read-definition ()
  (make-tool-definition
   :id :read
   :description
   "Read a UTF-8 text file inside the permitted workspace roots. Paths may be relative to the workspace directory. Output is bounded by start line, line count, and byte count; oversized results may spill to artifacts."
   :parameters
   (list (make-tool-parameter :name :path :type 'string :required-p t
                              :description "File path (relative to the workspace directory or absolute inside permitted roots).")
         (make-tool-parameter :name :start-line :type '(integer 1) :default 1
                              :description "1-based line number to start reading from.")
         (make-tool-parameter :name :max-lines :type '(integer 1) :default 2000
                              :description "Maximum number of lines to read.")
         (make-tool-parameter :name :max-bytes :type '(integer 1) :default 200000
                              :description "Maximum UTF-8 bytes to return (capped at 1048576)."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun %tool-write-definition ()
  (make-tool-definition
   :id :write
   :description
   "Write UTF-8 text to a file inside the writable workspace root. Refuses symlink escapes and paths outside permitted roots. Optionally creates parent directories inside the authorized root."
   :parameters
   (list (make-tool-parameter :name :path :type 'string :required-p t
                              :description "Target file path.")
         (make-tool-parameter :name :content :type 'string :required-p t
                              :description "Complete UTF-8 file content.")
         (make-tool-parameter :name :create-directories :type '(member t nil)
                              :default t
                              :description "Create missing parent directories inside the workspace root."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-edit-definition ()
  (make-tool-definition
   :id :edit
   :description
   "Replace an exact text occurrence in a workspace file. Fails when the text is missing or ambiguous unless :REPLACE-ALL is true."
   :parameters
   (list (make-tool-parameter :name :path :type 'string :required-p t
                              :description "File path.")
         (make-tool-parameter :name :old-text :type 'string :required-p t
                              :description "Exact text to replace.")
         (make-tool-parameter :name :new-text :type 'string :required-p t
                              :description "Replacement text.")
         (make-tool-parameter :name :replace-all :type '(member t nil)
                              :default nil
                              :description "Replace every occurrence instead of rejecting ambiguity."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-apply-patch-definition ()
  (make-tool-definition
   :id :apply_patch
   :description
   "Apply one or more exact text replacements to a workspace file atomically after all replacements validate. Each edit object has :old-text, :new-text, and optional :replace-all."
   :parameters
   (list (make-tool-parameter :name :path :type 'string :required-p t
                              :description "File path.")
         (make-tool-parameter :name :edits :type 'list :required-p t
                              :description "List of edit objects with :old-text, :new-text, and optional :replace-all."))
   :output-type 'string
   :timeout 15
   :host-mode :in-process
   :concurrency-safety :exclusive
   :side-effect-p t))

(defun %tool-glob-definition ()
  (make-tool-definition
   :id :glob
   :description
   "Find regular files under a permitted directory matching a glob pattern (*, ?, **). Symlinks are not traversed. Results are relative to the search base and bounded."
   :parameters
   (list (make-tool-parameter :name :pattern :type 'string :required-p t
                              :description "Glob pattern relative to the search base, e.g. **/*.lisp.")
         (make-tool-parameter :name :path :type '(or null string) :default nil
                              :description "Optional directory to search, relative to the workspace directory or absolute inside permitted roots.")
         (make-tool-parameter :name :max-results :type '(integer 1) :default 200
                              :description "Maximum number of matching paths to return (capped at 5000)."))
   :output-type 'string
   :timeout 20
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun %tool-grep-definition ()
  (make-tool-definition
   :id :grep
   :description
   "Search text files under a permitted directory. By default PATTERN is a literal substring; set :FIXED-STRINGS to NIL for a simple regex (., *, +, ?, ^, $, character classes). Symlinks are not traversed and results are bounded."
   :parameters
   (list (make-tool-parameter :name :pattern :type 'string :required-p t
                              :description "Text or regex pattern.")
         (make-tool-parameter :name :path :type '(or null string) :default nil
                              :description "Optional directory to search.")
         (make-tool-parameter :name :include :type '(or null string) :default nil
                              :description "Optional glob filter applied to relative file paths.")
         (make-tool-parameter :name :fixed-strings :type '(member t nil)
                              :default t
                              :description "When true, match PATTERN literally; when NIL, use simple regex matching.")
         (make-tool-parameter :name :ignore-case :type '(member t nil)
                              :default nil
                              :description "Case-insensitive match.")
         (make-tool-parameter :name :max-matches :type '(integer 1) :default 100
                              :description "Maximum matching lines to return (capped at 2000).")
         (make-tool-parameter :name :max-line-chars :type '(integer 1) :default 300
                              :description "Maximum characters per reported line (capped at 2000)."))
   :output-type 'string
   :timeout 30
   :host-mode :in-process
   :concurrency-safety :parallel-safe
   :side-effect-p nil))

(defun builtin-filesystem-definitions ()
  (list (%tool-read-definition)
        (%tool-write-definition)
        (%tool-edit-definition)
        (%tool-apply-patch-definition)
        (%tool-glob-definition)
        (%tool-grep-definition)))

(defun %authorized-regular-file (execution-context path)
  (let ((canonical (authorize-tool-path execution-context path :read)))
    (when (null (pathname-name canonical))
      (%builtin-error "Path must name a regular file, got ~A." (namestring canonical)))
    canonical))

(defun %read-file-for-edit (execution-context path)
  (let ((canonical (%authorized-regular-file execution-context path)))
    (multiple-value-bind (text truncated)
        (%read-bounded-file canonical :start-line 1 :max-lines nil
                                      :max-bytes +builtin-max-edit-bytes+)
      (when truncated
        (%builtin-error "File ~A exceeds the ~D byte edit limit."
                        (namestring canonical) +builtin-max-edit-bytes+))
      (values canonical text))))

(defun %make-read-handler (workspace-directory)
  (lambda (arguments execution-context)
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (path (%resolve-workspace-path workspace-directory (getf arguments :path)))
           (start-line (getf arguments :start-line))
           (max-lines (getf arguments :max-lines))
           (max-bytes (min (getf arguments :max-bytes) +builtin-max-read-bytes+))
           (canonical (%authorized-regular-file execution-context path)))
      (multiple-value-bind (text truncated)
          (%read-bounded-file canonical :start-line start-line
                                        :max-lines max-lines
                                        :max-bytes max-bytes)
        (if truncated
            (format nil "~A~%[read truncated at ~D bytes or ~D lines from line ~D]"
                    text max-bytes max-lines start-line)
            text)))))

(defun %make-write-handler (workspace-directory)
  (lambda (arguments execution-context)
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (path-string
             (if (pathnamep (getf arguments :path))
                 (namestring (getf arguments :path))
                 (getf arguments :path)))
           (normalized (%normalize-absolute-path-string path-string workspace-directory))
           (content (getf arguments :content)))
      (when (> (%utf8-octet-length content) +builtin-max-write-bytes+)
        (%builtin-error "Content exceeds the ~D byte write limit." +builtin-max-write-bytes+))
      (%ensure-parent-directories execution-context normalized
                                   (getf arguments :create-directories))
      (let ((canonical (write-tool-file execution-context normalized content
                                        :if-exists :supersede)))
        (format nil "Wrote ~D bytes to ~A"
                (%utf8-octet-length content) (namestring canonical))))))

(defun %make-edit-handler (workspace-directory)
  (lambda (arguments execution-context)
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (path (%resolve-workspace-path workspace-directory (getf arguments :path))))
      (multiple-value-bind (canonical text)
          (%read-file-for-edit execution-context path)
        (multiple-value-bind (updated count)
            (%replace-occurrences text
                                  (getf arguments :old-text)
                                  (getf arguments :new-text)
                                  (getf arguments :replace-all))
          (write-tool-file execution-context canonical updated :if-exists :supersede)
          (format nil "Replaced ~D occurrence~:P in ~A"
                  count (namestring canonical)))))))

(defun %parse-patch-edit (edit index)
  (unless (and (listp edit) (evenp (length edit)))
    (%builtin-error "Patch edit ~D must be an object/plist, got ~S." index edit))
  (let ((allowed '(:old-text :new-text :replace-all))
        (seen '()))
    (loop for (key nil) on edit by #'cddr
          do (unless (member key allowed :test #'eq)
               (%builtin-error "Unknown patch edit ~D key ~S." index key))
             (when (member key seen :test #'eq)
               (%builtin-error "Duplicate patch edit ~D key ~S." index key))
             (push key seen))
    (unless (and (stringp (getf edit :old-text))
                 (stringp (getf edit :new-text)))
      (%builtin-error "Patch edit ~D requires string :OLD-TEXT and :NEW-TEXT." index))
    (let ((replace-all (getf edit :replace-all nil)))
      (unless (member replace-all '(t nil) :test #'eq)
        (%builtin-error "Patch edit ~D :REPLACE-ALL must be T or NIL." index))
      (list :old-text (getf edit :old-text)
            :new-text (getf edit :new-text)
            :replace-all replace-all))))

(defun %make-apply-patch-handler (workspace-directory)
  (lambda (arguments execution-context)
    (let ((edits (getf arguments :edits))
          (workspace-directory (%effective-workspace-directory
                                workspace-directory execution-context)))
      (unless (and (listp edits) edits)
        (%builtin-error "Patch requires at least one edit."))
      (let* ((parsed (loop for edit in edits
                           for index from 1
                           collect (%parse-patch-edit edit index)))
             (path (%resolve-workspace-path workspace-directory (getf arguments :path))))
        (multiple-value-bind (canonical text)
            (%read-file-for-edit execution-context path)
          (let ((updated text)
                (total 0))
            (dolist (edit parsed)
              (multiple-value-bind (next count)
                  (%replace-occurrences updated
                                        (getf edit :old-text)
                                        (getf edit :new-text)
                                        (getf edit :replace-all))
                (setf updated next
                      total (+ total count))))
            (write-tool-file execution-context canonical updated :if-exists :supersede)
            (format nil "Applied ~D edit~:P (~D replacement~:P) to ~A"
                    (length parsed) total (namestring canonical))))))))

(defun %search-base-directory (execution-context workspace-directory raw-path)
  (let* ((path (if raw-path
                   (%resolve-workspace-path workspace-directory raw-path)
                   (uiop:ensure-directory-pathname workspace-directory)))
         (canonical (authorize-tool-path execution-context path :read)))
    (when (pathname-name canonical)
      (%builtin-error "Search path must be a directory, got ~A." (namestring canonical)))
    (uiop:ensure-directory-pathname canonical)))

(defun %make-glob-handler (workspace-directory)
  (lambda (arguments execution-context)
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (pattern (getf arguments :pattern))
           (max-results (min (getf arguments :max-results) 5000))
           (base (%search-base-directory execution-context workspace-directory
                                         (getf arguments :path)))
           (matches '())
           (truncated nil))
      (multiple-value-bind (files files-truncated)
          (%collect-regular-files base :max-files +builtin-max-walk-files+)
        (setf truncated files-truncated)
        (dolist (file files)
          (let ((relative (%relative-path-string base file)))
            (when (%glob-match-p pattern relative)
              (if (>= (length matches) max-results)
                  (progn (setf truncated t) (return))
                  (push relative matches)))))
        (let ((result (nreverse matches)))
          (cond
            ((null result)
             (if truncated
                 "No files matched (search truncated before completion)."
                 "No files matched."))
            (t
             (let ((text (%join-lines result)))
               (if truncated
                   (format nil "~A~%[results truncated after ~D match~:P]"
                           text (length result))
                   text)))))))))

(defun %grep-line-match-p (line pattern fixed-strings ignore-case)
  (if fixed-strings
      (not (null (if ignore-case
                     (search (string-downcase pattern) (string-downcase line))
                     (search pattern line))))
      (%regex-match-p pattern line :ignore-case ignore-case)))

(defun %make-grep-handler (workspace-directory)
  (lambda (arguments execution-context)
    (let* ((workspace-directory (%effective-workspace-directory
                                 workspace-directory execution-context))
           (pattern (getf arguments :pattern))
           (include (getf arguments :include))
           (fixed-strings (getf arguments :fixed-strings))
           (ignore-case (getf arguments :ignore-case))
           (max-matches (min (getf arguments :max-matches) 2000))
           (max-line-chars (min (getf arguments :max-line-chars) 2000))
           (base (%search-base-directory execution-context workspace-directory
                                         (getf arguments :path)))
           (matches '())
           (match-count 0)
           (truncated nil))
      (when (zerop (length pattern))
        (%builtin-error "Search pattern must not be empty."))
      (multiple-value-bind (files files-truncated)
          (%collect-regular-files base :max-files +builtin-max-walk-files+)
        (setf truncated files-truncated)
        (dolist (file files)
          (when truncated (return))
          (let ((relative (%relative-path-string base file)))
            (when (or (null include)
                      (%glob-match-p
                       include
                       (if (find #\/ include)
                           relative
                           (file-namestring file))))
              (unless (%file-binary-p file)
                (handler-case
                    (multiple-value-bind (text file-truncated)
                        (%read-bounded-file file :start-line 1 :max-lines nil
                                                 :max-bytes (* 2 1024 1024))
                      (declare (ignore file-truncated))
                      (let ((line-number 0))
                        (dolist (line (uiop:split-string text :separator '(#\Newline)))
                          (incf line-number)
                          (when (%grep-line-match-p line pattern fixed-strings ignore-case)
                            (if (>= match-count max-matches)
                                (progn (setf truncated t) (return))
                                (progn
                                  (incf match-count)
                                  (let ((shown (if (> (length line) max-line-chars)
                                                   (concatenate 'string
                                                                (subseq line 0 max-line-chars)
                                                                "...")
                                                   line)))
                                    (push (format nil "~A:~D: ~A"
                                                  relative line-number shown)
                                          matches))))))))
                  (builtin-tool-error () nil)))))))
      (let ((result (nreverse matches)))
        (cond
          ((null result)
           (if truncated
               "No matches found (search truncated after file or match limits)."
               "No matches found."))
          (t
           (let ((text (%join-lines result)))
             (if truncated
                 (format nil "~A~%[matches truncated after ~D match~:P]" text match-count)
                 text))))))))

(defun make-filesystem-handlers (workspace-directory)
  (list :read (%make-read-handler workspace-directory)
        :write (%make-write-handler workspace-directory)
        :edit (%make-edit-handler workspace-directory)
        :apply_patch (%make-apply-patch-handler workspace-directory)
        :glob (%make-glob-handler workspace-directory)
        :grep (%make-grep-handler workspace-directory)))
