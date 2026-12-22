;;; Lightweight README.md / README.zh.md consistency checker.
;;; Verifies heading structure, fenced code block equality, relative link
;;; validity, and cross-language link target parity (ignoring the language
;;; switch link).

(require :asdf)

(defpackage #:lisp-harness-docs-check
  (:use #:cl)
  (:export #:main))

(in-package #:lisp-harness-docs-check)

(defun %read-lines (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (loop for line = (read-line stream nil nil)
          while line
          collect line)))

(defun %fence-line-p (line)
  (let ((trimmed (string-left-trim '(#\Space #\Tab) line)))
    (and (>= (length trimmed) 3)
         (string= "```" trimmed :end2 3))))

(defun %heading-level (line)
  (let ((count 0)
        (length (length line)))
    (loop while (and (< count length)
                     (char= (char line count) #\#))
          do (incf count))
    (when (and (plusp count)
               (<= count 6)
               (< count length)
               (member (char line count) '(#\Space #\Tab)))
      count)))

(defun %heading-text (line level)
  (string-trim '(#\Space #\Tab) (subseq line level)))

(defun %mask-inline-code (line)
  "Return a copy of LINE with inline `code` spans blanked out."
  (let ((masked (copy-seq line))
        (position 0)
        (length (length line)))
    (loop while (< position length)
          do (if (char= (char masked position) #\`)
                 (let ((end (position #\` masked :start (1+ position))))
                   (if end
                       (progn
                         (loop for index from position to end
                               do (setf (char masked index) #\Space))
                         (setf position (1+ end)))
                       (incf position)))
                 (incf position)))
    masked))

(defun %extract-link-targets (line)
  (let ((masked (%mask-inline-code line))
        (position 0)
        (targets '()))
    (loop
      (let ((marker (search "](" masked :start2 position)))
        (unless marker
          (return (nreverse targets)))
        (let* ((target-start (+ marker 2))
               (end (position #\) masked :start target-start)))
          (if end
              (progn
                (push (string-trim '(#\Space #\Tab)
                                   (subseq line target-start end))
                      targets)
                (setf position (1+ end)))
              (return (nreverse targets))))))))

(defun %parse-document (path label)
  (let ((lines (%read-lines path))
        (headings '())
        (blocks '())
        (links '())
        (errors '())
        (in-code nil)
        (current-lines '())
        (block-start nil))
    (loop for line in lines
          for line-number from 1
          do (cond
               ((%fence-line-p line)
                (if in-code
                    (progn
                      (push line current-lines)
                      (push (list :start block-start
                                  :lines (reverse current-lines))
                            blocks)
                      (setf in-code nil
                            current-lines nil
                            block-start nil))
                    (setf in-code t
                          current-lines (list line)
                          block-start line-number)))
               (in-code
                (push line current-lines))
               (t
                (let ((level (%heading-level line)))
                  (when level
                    (push (list :level level
                                :line line-number
                                :text (%heading-text line level))
                          headings)))
                (dolist (target (%extract-link-targets line))
                  (push (list :line line-number :target target) links)))))
    (when in-code
      (push (format nil "~A: unclosed fenced code block starting at line ~D."
                    label block-start)
            errors))
    (list :path path
          :label label
          :headings (nreverse headings)
          :blocks (nreverse blocks)
          :links (nreverse links)
          :errors (nreverse errors))))

(defun %external-link-p (target)
  (or (zerop (length target))
      (char= (char target 0) #\#)
      (uiop:string-prefix-p "//" target)
      (let ((lower (string-downcase target)))
        (some (lambda (prefix)
                (uiop:string-prefix-p prefix lower))
              '("http://" "https://" "mailto:" "ftp://" "tel:")))))

(defun %strip-fragment (target)
  (let ((hash (position #\# target)))
    (if hash
        (subseq target 0 hash)
        target)))

(defun %resolve-target (document-path target)
  (let* ((trimmed (string-trim '(#\Space #\Tab) target))
         (unwrapped (if (and (>= (length trimmed) 2)
                             (char= (char trimmed 0) #\<)
                             (char= (char trimmed (1- (length trimmed))) #\>))
                        (subseq trimmed 1 (1- (length trimmed)))
                        trimmed))
         (path-text (%strip-fragment unwrapped))
         (base (uiop:pathname-directory-pathname document-path)))
    (when (plusp (length path-text))
      (merge-pathnames (pathname path-text) base))))

(defun %check-relative-links (document)
  (let ((errors '())
        (checked 0)
        (label (getf document :label))
        (path (getf document :path)))
    (dolist (link (getf document :links))
      (let ((target (getf link :target)))
        (unless (%external-link-p target)
          (incf checked)
          (let ((resolved
                  (handler-case (%resolve-target path target)
                    (error (condition)
                      (push (format nil "~A:~D: invalid link target ~S: ~A."
                                    label (getf link :line) target condition)
                            errors)
                      nil))))
            (when (and resolved
                       (not (or (uiop:file-exists-p resolved)
                                (uiop:directory-exists-p resolved))))
              (push (format nil "~A:~D: broken relative link ~S (resolved to ~A)."
                            label (getf link :line) target resolved)
                    errors))))))
    (values (nreverse errors) checked)))

(defun %language-switch-target (document target)
  (let ((name (file-namestring (getf document :path))))
    (cond
      ((string= name "README.md")
       (if (string= target "README.zh.md")
           "<language-switch>"
           target))
      ((string= name "README.zh.md")
       (if (string= target "README.md")
           "<language-switch>"
           target))
      (t target))))

(defun %compare-headings (english chinese)
  (let ((en (getf english :headings))
        (zh (getf chinese :headings))
        (errors '()))
    (unless (= (length en) (length zh))
      (push (format nil "heading count mismatch: README.md has ~D, README.zh.md has ~D."
                    (length en) (length zh))
            errors))
    (loop for left in en
          for right in zh
          for index from 1
          unless (= (getf left :level) (getf right :level))
            do (push (format nil "heading #~D level mismatch: README.md line ~D is ~D, README.zh.md line ~D is ~D."
                             index
                             (getf left :line) (getf left :level)
                             (getf right :line) (getf right :level))
                     errors))
    (nreverse errors)))

(defun %first-differing-line (left-lines right-lines)
  (loop for left in left-lines
        for right in right-lines
        for index from 1
        unless (string= left right)
          do (return (list :index index :left left :right right))
        finally (return
                  (cond
                    ((= (length left-lines) (length right-lines)) nil)
                    (t (list :index (1+ (min (length left-lines)
                                             (length right-lines)))
                             :left nil
                             :right nil))))))

(defun %compare-code-blocks (english chinese)
  (let ((en (getf english :blocks))
        (zh (getf chinese :blocks))
        (errors '()))
    (unless (= (length en) (length zh))
      (push (format nil "fenced code block count mismatch: README.md has ~D, README.zh.md has ~D."
                    (length en) (length zh))
            errors))
    (loop for left in en
          for right in zh
          for index from 1
          unless (equal (getf left :lines) (getf right :lines))
            do (let ((difference (%first-differing-line (getf left :lines)
                                                         (getf right :lines))))
                 (push (format nil "code block #~D differs (README.md starts at line ~D, README.zh.md starts at line ~D; first difference line ~D)."
                               index
                               (getf left :start)
                               (getf right :start)
                               (or (getf difference :index) 1))
                       errors)))
    (nreverse errors)))

(defun %compare-link-targets (english chinese)
  (let ((en (mapcar (lambda (link)
                      (%language-switch-target english (getf link :target)))
                    (getf english :links)))
        (zh (mapcar (lambda (link)
                      (%language-switch-target chinese (getf link :target)))
                    (getf chinese :links)))
        (errors '()))
    (unless (= (length en) (length zh))
      (push (format nil "link count mismatch: README.md has ~D, README.zh.md has ~D."
                    (length en) (length zh))
            errors))
    (loop for left in en
          for right in zh
          for index from 1
          unless (string= left right)
            do (push (format nil "link #~D target mismatch: README.md has ~S, README.zh.md has ~S."
                             index left right)
                     errors))
    (nreverse errors)))

(defun %script-root ()
  (let* ((script (or *load-truename* *compile-file-truename*))
         (scripts-dir (uiop:pathname-directory-pathname script)))
    (uiop:pathname-parent-directory-pathname scripts-dir)))

(defun %repo-root (arguments)
  (if arguments
      (uiop:ensure-directory-pathname (pathname (first arguments)))
      (%script-root)))

(defun %check-docs (root)
  (let* ((english-path (merge-pathnames "README.md" root))
         (chinese-path (merge-pathnames "README.zh.md" root)))
    (unless (uiop:file-exists-p english-path)
      (error "README.md does not exist under ~A." root))
    (unless (uiop:file-exists-p chinese-path)
      (error "README.zh.md does not exist under ~A." root))
    (let* ((english (%parse-document english-path "README.md"))
           (chinese (%parse-document chinese-path "README.zh.md"))
           (errors '())
           (relative-count 0))
      (dolist (error (getf english :errors))
        (push error errors))
      (dolist (error (getf chinese :errors))
        (push error errors))
      (dolist (error (%compare-headings english chinese))
        (push error errors))
      (dolist (error (%compare-code-blocks english chinese))
        (push error errors))
      (dolist (error (%compare-link-targets english chinese))
        (push error errors))
      (multiple-value-bind (link-errors checked)
          (%check-relative-links english)
        (incf relative-count checked)
        (dolist (error link-errors)
          (push error errors)))
      (multiple-value-bind (link-errors checked)
          (%check-relative-links chinese)
        (incf relative-count checked)
        (dolist (error link-errors)
          (push error errors)))
      (let ((sorted (nreverse errors)))
        (if sorted
            (progn
              (format *error-output* "Documentation consistency check FAILED:~%")
              (dolist (error sorted)
                (format *error-output* "  - ~A~%" error))
              nil)
            (progn
              (format t "Documentation consistency check OK: README.md <-> README.zh.md (~D headings, ~D code blocks, ~D relative links checked).~%"
                      (length (getf english :headings))
                      (length (getf english :blocks))
                      relative-count)
              t))))))

(defun %print-usage (&optional (stream *standard-output*))
  (format stream "Usage: scripts/check-docs.sh [PROJECT_ROOT]~%~
Checks README.md against README.zh.md for matching heading levels, identical~%~
fenced code blocks, cross-language link targets, and valid relative links.~%"))

(defun main (arguments)
  (cond
    ((and arguments
          (member (first arguments) '("-h" "--help") :test #'string=))
     (%print-usage)
     0)
    ((> (length arguments) 1)
     (format *error-output* "ERROR: expected at most one PROJECT_ROOT argument.~%")
     (%print-usage *error-output*)
     2)
    ((and arguments
          (uiop:string-prefix-p "-" (first arguments)))
     (format *error-output* "ERROR: unknown argument ~S.~%" (first arguments))
     (%print-usage *error-output*)
     2)
    ((%check-docs (%repo-root arguments))
     0)
    (t 1)))

(let ((arguments (rest sb-ext:*posix-argv*)))
  (handler-case
      (let ((exit-code (main arguments)))
        (finish-output)
        (uiop:quit exit-code))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
