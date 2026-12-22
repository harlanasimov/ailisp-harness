;;; Reproducible architecture baseline metrics: package exports, source file
;;; hotspots, and package dependency graph statistics.

(require :asdf)

(defpackage #:ailh-architecture-metrics
  (:use #:cl)
  (:export #:main))

(in-package #:ailh-architecture-metrics)

(defun %package-designator-name (designator)
  (etypecase designator
    (symbol (string-downcase (symbol-name designator)))
    (string (string-downcase designator))))

(defun %read-defpackage-form (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil)
          (*read-suppress* nil))
      (loop for form = (read stream nil :eof)
            until (eq form :eof)
            when (and (consp form)
                      (symbolp (first form))
                      (string-equal (symbol-name (first form)) "DEFPACKAGE"))
              return form
            finally (error "No defpackage form found in ~A." pathname)))))

(defun %defpackage-export-count (form)
  (let ((count 0))
    (dolist (option (cddr form))
      (when (and (consp option)
                 (symbolp (first option))
                 (string-equal (symbol-name (first option)) "EXPORT"))
        (incf count (length (rest option)))))
    count))

(defun %package-export-counts (root)
  (let ((source-root (merge-pathnames "src/" (uiop:ensure-directory-pathname root))))
    (unless (uiop:directory-exists-p source-root)
      (error "Source directory does not exist: ~A" source-root))
    (let ((files (directory (merge-pathnames "**/package.lisp" source-root))))
      (when (null files)
        (error "No package.lisp files found under ~A" source-root))
      (let ((counts '()))
        (dolist (pathname (sort files #'string< :key #'namestring))
          (let* ((form (%read-defpackage-form pathname))
                 (name (%package-designator-name (second form))))
            (push (cons name (%defpackage-export-count form)) counts)))
        (sort counts
              (lambda (left right)
                (let ((left-count (cdr left))
                      (right-count (cdr right)))
                  (if (= left-count right-count)
                      (string< (car left) (car right))
                      (> left-count right-count)))))))))

(defun %source-files (root)
  (let ((source-root (merge-pathnames "src/" (uiop:ensure-directory-pathname root))))
    (sort (directory (merge-pathnames "**/*.lisp" source-root))
          #'string<
          :key #'namestring)))

(defun %line-count (pathname)
  (count #\Newline (uiop:read-file-string pathname)))

(defun %relative-source-path (root pathname)
  (let ((root-string (namestring (uiop:ensure-directory-pathname (truename root))))
        (path-string (namestring (truename pathname))))
    (if (and (>= (length path-string) (length root-string))
             (string= root-string path-string :end2 (length root-string)))
        (subseq path-string (length root-string))
        path-string)))

(defun %source-file-metrics (root)
  (let ((files (%source-files root)))
    (sort
     (mapcar (lambda (pathname)
               (cons (%relative-source-path root pathname)
                     (%line-count pathname)))
             files)
     (lambda (left right)
       (if (= (cdr left) (cdr right))
           (string< (car left) (car right))
           (> (cdr left) (cdr right)))))))

(defun %package-graph-statistics (root)
  (let* ((script (merge-pathnames "scripts/check-package-dependencies.sh"
                                  (uiop:ensure-directory-pathname root)))
         (output (multiple-value-bind (output error-output code)
                     (uiop:run-program
                      (list (namestring script) "--format" "sexp"
                            (namestring (uiop:ensure-directory-pathname root)))
                      :output :string
                      :error-output :string
                      :ignore-error-status t)
                   (declare (ignore error-output code))
                   output))
         (*read-eval* nil)
         (data (read-from-string output)))
    (values (length (getf data :packages))
            (reduce #'+ (getf data :edges)
                    :key (lambda (edge) (1- (length edge))))
            (getf data :cycles))))

(defun %format-report (root)
  (let* ((exports (%package-export-counts root))
         (files (%source-file-metrics root))
         (total-exports (reduce #'+ exports :key #'cdr))
         (total-lines (reduce #'+ files :key #'cdr))
         (top-files (subseq files 0 (min 15 (length files)))))
    (multiple-value-bind (package-count edge-count cycles)
        (%package-graph-statistics root)
      (with-output-to-string (stream)
        (format stream "Architecture metrics~%~%")
        (format stream "Packages: ~D~%" package-count)
        (format stream "Package edges: ~D~%" edge-count)
        (format stream "Cycles: ~A~%" (if cycles (length cycles) "none"))
        (format stream "Total exported symbols: ~D~%" total-exports)
        (format stream "Source files: ~D~%" (length files))
        (format stream "Source lines: ~D~%~%" total-lines)
        (format stream "Exports by package~%")
        (dolist (entry exports)
          (format stream "  ~A: ~D~%" (car entry) (cdr entry)))
        (format stream "~%Large-file hotspots (top ~D)~%" (length top-files))
        (dolist (entry top-files)
          (format stream "  ~A: ~D lines~%" (car entry) (cdr entry)))))))

(defun %script-root ()
  (let ((script (or *load-truename* *compile-file-truename*)))
    (if script
        (uiop:pathname-parent-directory-pathname
         (uiop:pathname-directory-pathname script))
        (uiop:ensure-directory-pathname (truename ".")))))

(defun %print-usage (&optional (stream *standard-output*))
  (format stream "Usage: scripts/architecture-metrics.sh [PROJECT_ROOT]~%~
Prints reproducible package export, source hotspot, and package graph metrics.~%"))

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
    (t
     (let ((root (if arguments
                     (uiop:ensure-directory-pathname (pathname (first arguments)))
                     (%script-root))))
       (write-string (%format-report root))
       0))))

(let ((arguments (uiop:command-line-arguments)))
  (handler-case
      (let ((exit-code (main arguments)))
        (finish-output)
        (uiop:quit exit-code))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
