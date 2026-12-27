;;; Run the mini-harness example:
;;;   sbcl --noinform --non-interactive --load examples/mini-harness/run.lisp

(require :asdf)

(let* ((script (or *load-truename* *compile-file-truename*))
       (example-directory (uiop:pathname-directory-pathname script))
       (repository-root (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          example-directory))))
  ;; Register the repository's ASDF definitions (the Harness product system is
  ;; not loaded) and the mini-harness system definition.
  (asdf:load-asd (merge-pathnames "ailh.asd" repository-root))
  (asdf:load-asd (merge-pathnames "mini-harness.asd" example-directory))
  (asdf:load-system "mini-harness"))

(uiop:symbol-call :mini-harness :run-app)
