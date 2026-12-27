;;; Run the mini-agent example:
;;;   sbcl --noinform --non-interactive --load examples/mini-agent/run.lisp

(require :asdf)

(let* ((script (or *load-truename* *compile-file-truename*))
       (example-directory (uiop:pathname-directory-pathname script))
       (repository-root (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          example-directory))))
  ;; Register the repository's ASDF definitions (no Harness application is
  ;; loaded) and the standalone mini-agent system definition.
  (asdf:load-asd (merge-pathnames "ailh.asd" repository-root))
  (asdf:load-asd (merge-pathnames "mini-agent.asd" example-directory))
  (asdf:load-system "mini-agent"))

(uiop:symbol-call :mini-agent :run-app)
