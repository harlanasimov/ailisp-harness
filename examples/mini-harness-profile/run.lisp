;;; Run the profile-driven mini-harness example:
;;;   sbcl --noinform --non-interactive --load examples/mini-harness-profile/run.lisp

(require :asdf)

(let* ((script (or *load-truename* *compile-file-truename*))
       (example-directory (uiop:pathname-directory-pathname script))
       (repository-root (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          example-directory)))
       (plugin-directory (merge-pathnames "examples/plugins/" repository-root))
       (artifact-directory
         (merge-pathnames "ailisp-mini-harness-profile-artifacts/"
                          (uiop:temporary-directory))))
  (asdf:load-asd (merge-pathnames "ailh.asd" repository-root))
  (asdf:load-asd (merge-pathnames "mini-harness-profile.asd" example-directory))
  (asdf:load-system "mini-harness-profile")
  (ensure-directories-exist artifact-directory)
  (unwind-protect
       (uiop:symbol-call :mini-harness-profile :run-app
                         :plugin-directory (namestring plugin-directory)
                         :artifact-directory (namestring artifact-directory))
    (uiop:delete-directory-tree artifact-directory
                                :validate t
                                :if-does-not-exist :ignore)))
