(in-package #:ailh-session)

;;; Shared session file-store helpers

(defun %canonical-store-directory (directory)
  (unless (or (stringp directory) (pathnamep directory))
    (error 'invalid-session-store
           :reason (format nil "Session store directory must be a string or pathname, got ~S."
                           directory)))
  (handler-case
      (let ((path (uiop:ensure-directory-pathname directory)))
        (unless (eq :absolute (first (pathname-directory path)))
          (error 'invalid-session-store
                 :reason (format nil "Session store directory ~S must be absolute." directory)))
        (let ((existing (probe-file path)))
          (cond
            ((and existing (pathname-name existing))
             (error 'invalid-session-store
                    :reason (format nil "Session store path ~S exists and is not a directory."
                                    directory)))
            (existing
             (uiop:ensure-directory-pathname (truename existing)))
            (t
             path))))
    (invalid-session-store (condition)
      (error condition))
    (error (condition)
      (error 'invalid-session-store
             :reason (format nil "Invalid session store directory ~S: ~A" directory condition)))))

(defun %call-store-io (description thunk)
  (handler-case
      (funcall thunk)
    (session-error (condition)
      (error condition))
    (error (condition)
      (error 'session-persistence-error
             :reason (format nil "~A: ~A" description condition)))))

(defun %read-session-sexp (pathname)
  (%call-store-io
   (format nil "Could not read session file ~A" pathname)
   (lambda ()
     (with-open-file (stream pathname :direction :input :external-format :utf-8)
       (handler-case
           (let ((*read-eval* nil)
                 (*package* (find-package '#:ailh-session))
                 (*readtable* (copy-readtable nil))
                 (eof (gensym "EOF")))
             (let ((form (read stream nil eof)))
               (when (eq form eof)
                 (%invalid-data "Session file is empty."))
               (let ((trailing (read stream nil eof)))
                 (unless (eq trailing eof)
                   (%invalid-data "Session file contains trailing data.")))
               form))
         (invalid-session-data (condition)
           (error condition))
         (error (condition)
           (%invalid-data
            (format nil "Could not parse session file ~A: ~A" pathname condition))))))))
