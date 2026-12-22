;;; Package dependency graph extraction and cycle guard for production packages.
;;; Scans src/**/package.lisp, derives edges from defpackage :use and
;;; :import-from/:shadowing-import-from forms, prints the graph, and exits
;;; nonzero when a package dependency cycle exists.

(require :asdf)

(defpackage #:ailh-package-dependency-check
  (:use #:cl)
  (:export #:main))

(in-package #:ailh-package-dependency-check)

(defun %package-designator-name (designator)
  (etypecase designator
    (symbol (string-downcase (symbol-name designator)))
    (string (string-downcase designator))))

(defun %defpackage-name (form)
  (let ((name (second form)))
    (if (or (symbolp name) (stringp name))
        (%package-designator-name name)
        (error "Unsupported package designator in ~S." name))))

(defun %defpackage-dependencies (form)
  (let ((dependencies '()))
    (dolist (option (cddr form))
      (when (and (consp option) (symbolp (first option)))
        (let ((key (string-downcase (symbol-name (first option)))))
          (cond
            ((string= key "use")
             (dolist (designator (rest option))
               (when (or (symbolp designator) (stringp designator))
                 (push (%package-designator-name designator) dependencies))))
            ((or (string= key "import-from")
                 (string= key "shadowing-import-from"))
             (let ((designator (second option)))
               (when (or (symbolp designator) (stringp designator))
                 (push (%package-designator-name designator) dependencies))))))))
    (sort (remove-duplicates dependencies :test #'string=) #'string<)))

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

(defun %package-definition-files (directory)
  (let ((directory (uiop:ensure-directory-pathname directory)))
    (when (null (uiop:directory-exists-p directory))
      (error "Directory does not exist: ~A" directory))
    (sort
     (append
      (remove-if-not
       (lambda (pathname)
         (string-equal "package.lisp" (file-namestring pathname)))
       (uiop:directory-files directory "*.lisp"))
      (mapcan #'%package-definition-files (uiop:subdirectories directory)))
     #'string<
     :key #'namestring)))

(defun %project-package-files (root)
  (let ((source-root (merge-pathnames "src/" (uiop:ensure-directory-pathname root))))
    (unless (uiop:directory-exists-p source-root)
      (error "Source directory does not exist: ~A" source-root))
    (%package-definition-files source-root)))

(defun %build-package-graph (files)
  (let ((entries '())
        (seen (make-hash-table :test #'equal)))
    (dolist (file files)
      (let* ((form (%read-defpackage-form file))
             (name (%defpackage-name form))
             (previous (gethash name seen)))
        (when previous
          (error "Duplicate defpackage ~A in ~A and ~A."
                 name previous file))
        (setf (gethash name seen) file)
        (push (cons name (%defpackage-dependencies form)) entries)))
    (let* ((entries (sort entries #'string< :key #'car))
           (names (mapcar #'car entries)))
      (mapcar (lambda (entry)
                (cons (car entry)
                      (remove-if-not
                       (lambda (dependency)
                         (member dependency names :test #'string=))
                       (cdr entry))))
              entries))))

(defun %canonical-cycle (cycle)
  (let* ((body (butlast cycle))
         (smallest (reduce (lambda (left right)
                             (if (string< left right) left right))
                           body))
         (start (position smallest body :test #'string=))
         (rotated (append (subseq body start) (subseq body 0 start))))
    (append rotated (list (first rotated)))))

(defun %package-cycles (graph)
  (let ((state (make-hash-table :test #'equal))
        (stack '())
        (cycles '()))
    (labels ((dependencies (name)
               (cdr (assoc name graph :test #'string=)))
             (visit (name)
               (setf (gethash name state) :gray)
               (push name stack)
               (dolist (dependency (dependencies name))
                 (case (gethash dependency state)
                   (:gray
                    (let* ((position (position dependency stack :test #'string=))
                           (cycle (append
                                   (reverse (subseq stack 0 (1+ position)))
                                   (list dependency))))
                      (push (%canonical-cycle cycle) cycles)))
                   ((nil)
                    (visit dependency))))
               (setf (gethash name state) :black)
               (pop stack)))
      (dolist (entry graph)
        (unless (gethash (car entry) state)
          (visit (car entry))))
      (sort (remove-duplicates cycles :test #'equal)
            #'string<
            :key (lambda (cycle)
                   (format nil "~{~A~^->~}" cycle))))))

(defun %format-package-graph (graph cycles)
  (let ((edge-count (reduce #'+ graph :key (lambda (entry) (length (cdr entry))))))
    (with-output-to-string (stream)
      (format stream "Package dependency graph: ~D packages, ~D edges~%"
              (length graph) edge-count)
      (dolist (entry graph)
        (format stream "  ~A -> ~A~%"
                (car entry)
                (if (cdr entry)
                    (format nil "~{~A~^, ~}" (cdr entry))
                    "(none)")))
      (if cycles
          (progn
            (format stream "Cycles: ~D~%" (length cycles))
            (dolist (cycle cycles)
              (format stream "  ~{~A~^ -> ~}~%" cycle)))
          (format stream "Cycles: none~%")))))

(defun %write-sexp-package-graph (graph cycles stream)
  (let ((*print-pretty* nil)
        (*print-circle* nil))
    (write (list :packages (mapcar #'car graph)
                 :edges (mapcar (lambda (entry)
                                  (cons (car entry) (copy-list (cdr entry))))
                                graph)
                 :cycles cycles)
           :stream stream)
    (terpri stream)))

(defun %script-root ()
  (let ((script (or *load-truename* *compile-file-truename*)))
    (if script
        (uiop:pathname-parent-directory-pathname
         (uiop:pathname-directory-pathname script))
        (uiop:ensure-directory-pathname (truename ".")))))

(defun %print-usage (&optional (stream *standard-output*))
  (format stream "Usage: scripts/check-package-dependencies.sh [--format text|sexp] [PROJECT_ROOT]~%~
Checks production src/**/package.lisp dependency edges for package cycles.~%"))

(defun main (arguments)
  (let ((format :text)
        (root nil)
        (remaining (copy-list arguments)))
    (loop while remaining
          for argument = (pop remaining)
          do (cond
               ((member argument '("-h" "--help") :test #'string=)
                (%print-usage)
                (return-from main 0))
               ((string= argument "--format")
                (unless remaining
                  (format *error-output*
                          "ERROR: --format requires text or sexp.~%")
                  (return-from main 2))
                (let ((value (pop remaining)))
                  (cond
                    ((string-equal value "text")
                     (setf format :text))
                    ((string-equal value "sexp")
                     (setf format :sexp))
                    (t
                     (format *error-output*
                             "ERROR: unknown format ~S.~%" value)
                     (return-from main 2)))))
               ((uiop:string-prefix-p "-" argument)
                (format *error-output* "ERROR: unknown argument ~S.~%" argument)
                (%print-usage *error-output*)
                (return-from main 2))
               ((null root)
                (setf root argument))
               (t
                (format *error-output*
                        "ERROR: expected at most one PROJECT_ROOT argument.~%")
                (%print-usage *error-output*)
                (return-from main 2))))
    (let* ((root (if root
                     (uiop:ensure-directory-pathname (pathname root))
                     (%script-root)))
           (files (%project-package-files root))
           (graph (%build-package-graph files))
           (cycles (%package-cycles graph)))
      (ecase format
        (:text
         (write-string (%format-package-graph graph cycles)))
        (:sexp
         (%write-sexp-package-graph graph cycles *standard-output*)))
      (if cycles 1 0))))

(let ((arguments (uiop:command-line-arguments)))
  (handler-case
      (let ((exit-code (main arguments)))
        (finish-output)
        (uiop:quit exit-code))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
