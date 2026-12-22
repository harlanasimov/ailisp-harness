(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %package-graph-script ()
  (namestring
   (merge-pathnames "scripts/check-package-dependencies.sh"
                    (asdf:system-source-directory "ailh"))))

(defun %run-package-graph-check (arguments)
  (sb-ext:with-timeout 30
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (%package-graph-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defmacro %package-graph-with-temp-dir ((directory) &body body)
  (let ((raw (gensym "RAW"))
        (base (gensym "BASE")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-package-graph-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defun %write-package-fixture (directory relative name &rest options)
  (let ((pathname (merge-pathnames relative directory)))
    (ensure-directories-exist pathname)
    (with-open-file (stream pathname
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (format stream "(defpackage #:~A~%  (:use #:cl)~%~{  ~A~%~})~%"
              name options))
    pathname))

(test production-package-dependency-graph-has-no-cycles
  (multiple-value-bind (code output error-output)
      (%run-package-graph-check (list (namestring (asdf:system-source-directory "ailh"))))
    (is (= 0 code))
    (is (search "Package dependency graph:" output))
    (is (search " ailh-persistence -> " output))
    (is (search "Cycles: none" output))
    (is (string= "" error-output))))

(test package-dependency-graph-detects-seeded-cycle
  (%package-graph-with-temp-dir (directory)
    (%write-package-fixture directory "src/cycle-a/package.lisp" "cycle-a"
                            "(:import-from #:cycle-b #:x)")
    (%write-package-fixture directory "src/cycle-b/package.lisp" "cycle-b"
                            "(:use #:cycle-c)")
    (%write-package-fixture directory "src/cycle-c/package.lisp" "cycle-c"
                            "(:import-from #:cycle-a #:x)")
    (multiple-value-bind (code output error-output)
        (%run-package-graph-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "Cycles: 1" output))
      (is (search "cycle-a -> cycle-b -> cycle-c -> cycle-a" output))
      (is (string= "" error-output)))))
