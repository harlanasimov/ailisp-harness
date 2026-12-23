(in-package #:ailh-tests)

(defmacro m24-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-m24-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,path))
            :validate t :if-does-not-exist :ignore))))))

(defun m24-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create :external-format :utf-8)
    (write-string text stream))
  path)

(defun m24-read-data (text)
  (let ((*package* (find-package '#:keyword))
        (*read-eval* nil))
    (read-from-string text)))

(defun m24-write-skill (directory id content)
  (m23-write-skill directory id content))

(defun m24-example-plugin-directory ()
  (asdf:system-relative-pathname "ailh-tests" "examples/plugins/example/"))
