(in-package #:lisp-harness.tools)

(defun %boundary-tool-id (execution-context)
  (or (let ((permission (tool-execution-context-permission execution-context)))
        (and permission (tool-permission-tool-id permission)))
      (let ((definition (tool-execution-context-definition execution-context)))
        (and definition (tool-definition-id definition)))))

(defun %permission-denied (execution-context operation target reason)
  (error 'tool-permission-denied
         :tool-id (%boundary-tool-id execution-context)
         :operation operation
         :target target
         :reason reason))

(defun %process-error (execution-context reason)
  (error 'tool-process-error
         :tool-id (%boundary-tool-id execution-context)
         :reason reason))

(defun %active-tool-permission (execution-context operation target)
  (or (tool-execution-context-permission execution-context)
      (%permission-denied execution-context operation target
                          "No tool permission declaration is active for this execution.")))

(defun %absolute-pathname-p (pathname)
  (eq :absolute (first (pathname-directory pathname))))

(defun %coerce-path-designator (execution-context operation target value description)
  (cond
    ((pathnamep value) value)
    ((stringp value)
     (when (position #\Null value)
       (%permission-denied execution-context operation target
                           (format nil "~A must not contain NUL characters." description)))
     (handler-case
         (pathname value)
       (error (condition)
         (%permission-denied execution-context operation target
                             (format nil "Invalid ~A ~S: ~A" description value condition)))))
    (t
     (%permission-denied execution-context operation target
                         (format nil "~A must be a string or pathname, got ~S."
                                 description value)))))

(defun %canonical-root-directory-safe (root)
  (handler-case
      (let ((true (truename root)))
        (when (null (pathname-name true))
          (uiop:ensure-directory-pathname true)))
    (error () nil)))

(defun %pathname-under-p (target root)
  (let ((target-directory (pathname-directory target))
        (root-directory (pathname-directory root)))
    (and (listp target-directory)
         (listp root-directory)
         (>= (length target-directory) (length root-directory))
         (equal (subseq target-directory 0 (length root-directory))
                root-directory))))

(defun %canonical-target-path (execution-context raw-path mode original)
  (let ((operation (if (eq mode :read) :filesystem-read :filesystem-write)))
    (flet ((deny (reason)
             (%permission-denied execution-context operation original reason)))
      (cond
        ((probe-file raw-path)
         (handler-case
             (truename raw-path)
           (error (condition)
             (deny (format nil "Could not resolve path: ~A" condition)))))
        ((eq mode :read)
         (deny "Path does not exist."))
        (t
         (let ((name (pathname-name raw-path))
               (type (pathname-type raw-path)))
           (when (null name)
             (deny "Write target must name a file."))
           (let* ((parent (make-pathname :name nil :type nil :defaults raw-path))
                  (parent-probe (probe-file parent)))
             (unless (and parent-probe
                          (null (pathname-name (truename parent-probe))))
               (deny "Parent directory does not exist or is not a directory."))
             (let ((true-parent (uiop:ensure-directory-pathname (truename parent-probe))))
               (merge-pathnames (make-pathname :name name :type type) true-parent)))))))))

(defun authorize-tool-path (execution-context path mode)
  "Authorize PATH for MODE (:READ or :WRITE) using EXECUTION-CONTEXT's active permission.

PATH must be an absolute pathname/string. Symlinks and parent directories are
canonicalized before containment checks. Return the canonical target pathname;
signal TOOL-PERMISSION-DENIED when denied."
  (check-type execution-context <tool-execution-context>)
  (check-type mode (member :read :write))
  (let* ((operation (if (eq mode :read) :filesystem-read :filesystem-write))
         (permission (%active-tool-permission execution-context operation path))
         (roots (if (eq mode :read)
                    (tool-permission-filesystem-read-roots permission)
                    (tool-permission-filesystem-write-roots permission)))
         (raw-path (%coerce-path-designator execution-context operation path path "Path")))
    (unless (%absolute-pathname-p raw-path)
      (%permission-denied execution-context operation path "Path must be absolute."))
    (let ((canonical-target (%canonical-target-path execution-context raw-path mode path)))
      (unless (some (lambda (root)
                      (let ((canonical-root (%canonical-root-directory-safe root)))
                        (and canonical-root
                             (%pathname-under-p canonical-target canonical-root))))
                    roots)
        (%permission-denied
         execution-context operation path
         (format nil "Path is outside the permitted filesystem ~A roots." mode)))
      canonical-target)))

(defun read-tool-file (execution-context path)
  "Read and return the UTF-8 text content of PATH if permitted for read access."

  (check-type execution-context <tool-execution-context>)
  (let ((canonical (authorize-tool-path execution-context path :read)))
    (when (null (pathname-name canonical))
      (%permission-denied execution-context :filesystem-read path
                          "Path does not name a regular file."))
    (with-open-file (stream canonical :direction :input :external-format :utf-8)
      (with-output-to-string (output)
        (loop for character = (read-char stream nil nil)
              while character
              do (write-char character output))))))

(defun write-tool-file (execution-context path content &key (if-exists :error))
  "Write CONTENT as UTF-8 text to PATH if permitted for write access.

Return the canonical pathname. IF-EXISTS is :ERROR, :SUPERSEDE, or :APPEND."
  (check-type execution-context <tool-execution-context>)
  (check-type content string)
  (check-type if-exists (member :error :supersede :append))
  (let ((canonical (authorize-tool-path execution-context path :write)))
    (when (null (pathname-name canonical))
      (%permission-denied execution-context :filesystem-write path
                          "Path must name a file."))
    (with-open-file (stream canonical
                            :direction :output
                            :if-exists if-exists
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string content stream))
    canonical))

(defclass <tool-process-result> ()
  ((exit-code :initarg :exit-code
              :reader tool-process-result-exit-code)
   (stdout :initarg :stdout
           :initform ""
           :reader tool-process-result-stdout)
   (stderr :initarg :stderr
           :initform ""
           :reader tool-process-result-stderr))
  (:documentation "Result of a permitted child process execution."))

(defun %normalize-process-environment (execution-context environment)
  (let ((normalized (or environment (list (cons :lang "C")))))
    (unless (listp normalized)
      (%process-error execution-context
                      "Environment must be an alist of (KEYWORD . STRING) pairs."))
    (dolist (entry normalized)
      (unless (and (consp entry)
                   (keywordp (car entry))
                   (stringp (cdr entry))
                   (not (position #\Null (cdr entry))))
        (%process-error execution-context
                        (format nil "Invalid environment entry ~S (expected (KEYWORD . STRING))."
                                entry))))
    normalized))

(defun run-tool-process (execution-context program arguments &key directory environment)
  "Run an allowlisted executable with explicit arguments in a permitted directory.

PROGRAM must be an absolute executable path allowed by the active permission's
PROCESS-EXECUTABLES. ARGUMENTS must be a list of strings; no shell is invoked.
DIRECTORY is required and must be an allowed PROCESS-WORKING-DIRECTORY.
ENVIRONMENT is an optional alist of (KEYWORD . STRING); when omitted a minimal
clean environment containing only LANG=C is used and the parent environment is
never inherited. Return a <TOOL-PROCESS-RESULT>."
  (check-type execution-context <tool-execution-context>)
  (let* ((permission (%active-tool-permission execution-context :process program))
         (allowed-executables (tool-permission-process-executables permission))
         (allowed-directories (tool-permission-process-working-directories permission))
         (program-path (%coerce-path-designator execution-context :process program
                                                program "Program")))
    (unless (%absolute-pathname-p program-path)
      (%permission-denied execution-context :process program
                          "Program path must be absolute."))
    (let* ((probe (probe-file program-path))
           (true-program (and probe (truename probe))))
      (unless (and true-program (pathname-name true-program))
        (%permission-denied execution-context :process program
                            "Program does not exist or is not a regular file."))
      (unless (some (lambda (allowed)
                      (string= (namestring true-program) (namestring allowed)))
                    allowed-executables)
        (%permission-denied execution-context :process program
                            "Program is not in the permitted process executable allowlist."))
      (unless (and (listp arguments)
                   (every (lambda (argument)
                            (and (stringp argument)
                                 (not (position #\Null argument))))
                          arguments))
        (%process-error execution-context
                        "Process arguments must be a list of strings without NUL characters."))
      (unless directory
        (%permission-denied execution-context :process program
                            "A working directory is required for process execution."))
      (let* ((directory-path (%coerce-path-designator execution-context :process directory
                                                       directory "Working directory"))
             (directory-probe (and (%absolute-pathname-p directory-path)
                                   (probe-file directory-path)))
             (true-directory
               (and directory-probe
                    (let ((true (truename directory-probe)))
                      (and (null (pathname-name true))
                           (uiop:ensure-directory-pathname true))))))
        (unless (%absolute-pathname-p directory-path)
          (%permission-denied execution-context :process directory
                              "Working directory must be absolute."))
        (unless true-directory
          (%permission-denied execution-context :process directory
                              "Working directory does not exist or is not a directory."))
        (unless (some (lambda (allowed)
                        (let ((canonical-root (%canonical-root-directory-safe allowed)))
                          (and canonical-root
                               (%pathname-under-p true-directory canonical-root))))
                      allowed-directories)
          (%permission-denied execution-context :process directory
                              "Working directory is outside the permitted process working directories."))
        (let ((normalized-environment
                (%normalize-process-environment execution-context environment)))
          (handler-case
              (multiple-value-bind (stdout stderr exit-code)
                  (uiop:run-program (cons (namestring true-program) arguments)
                                    :force-shell nil
                                    :output :string
                                    :error-output :string
                                    :ignore-error-status t
                                    :directory true-directory
                                    :env normalized-environment)
                (make-instance '<tool-process-result>
                               :exit-code exit-code
                               :stdout (or stdout "")
                               :stderr (or stderr "")))
            (error (condition)
              (%process-error execution-context
                              (format nil "Failed to execute program ~S: ~A"
                                      program condition)))))))))
