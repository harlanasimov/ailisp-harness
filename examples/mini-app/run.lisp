;;; Run the standalone mini-app example:
;;;   sbcl --noinform --non-interactive --load examples/mini-app/run.lisp

(require :asdf)

(let* ((script (or *load-truename* *compile-file-truename*))
       (example-directory (uiop:pathname-directory-pathname script))
       (repository-root (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          example-directory))))
  ;; Register the repository's ASDF definitions (no Harness application is
  ;; loaded) and the standalone mini-app system definition.
  (asdf:load-asd (merge-pathnames "ailh.asd" repository-root))
  (asdf:load-asd (merge-pathnames "mini-app.asd" example-directory))
  (asdf:load-system "mini-app"))

(uiop:symbol-call :mini-app :run-app)
