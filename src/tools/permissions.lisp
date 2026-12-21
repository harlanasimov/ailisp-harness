(in-package #:lisp-harness.tools)

(defun %permission-invalid (reason)
  (error 'invalid-tool-permission :reason reason))

(defun %canonical-permission-directory (kind value)
  (unless (or (stringp value) (pathnamep value))
    (%permission-invalid
     (format nil "~A root must be a string or pathname, got ~S." kind value)))
  (handler-case
      (let ((directory (uiop:ensure-directory-pathname value)))
        (unless (eq :absolute (first (pathname-directory directory)))
          (%permission-invalid
           (format nil "~A root ~S must be an absolute directory." kind value)))
        (let ((true (truename directory)))
          (when (pathname-name true)
            (%permission-invalid
             (format nil "~A root ~S is not an existing directory." kind value)))
          (uiop:ensure-directory-pathname true)))
    (invalid-tool-permission (condition)
      (error condition))
    (error (condition)
      (%permission-invalid
       (format nil "Invalid ~A root ~S: ~A" kind value condition)))))

(defun %canonical-permission-directories (kind values)
  (unless (listp values)
    (%permission-invalid
     (format nil "~A roots must be a list of directory designators, got ~S." kind values)))
  (mapcar (lambda (value) (%canonical-permission-directory kind value)) values))

(defun %canonical-permission-executable (value)
  (unless (or (stringp value) (pathnamep value))
    (%permission-invalid
     (format nil "Permitted executable must be a string or pathname, got ~S." value)))
  (handler-case
      (let ((path (pathname value)))
        (unless (eq :absolute (first (pathname-directory path)))
          (%permission-invalid
           (format nil "Permitted executable ~S must be an absolute path." value)))
        (let* ((probe (probe-file path))
               (true (and probe (truename probe))))
          (unless (and true (pathname-name true))
            (%permission-invalid
             (format nil "Permitted executable ~S does not exist or is not a regular file."
                     value)))
          true))
    (invalid-tool-permission (condition)
      (error condition))
    (error (condition)
      (%permission-invalid
       (format nil "Invalid permitted executable ~S: ~A" value condition)))))

(defun %canonical-permission-executables (values)
  (unless (listp values)
    (%permission-invalid
     (format nil "Process executables must be a list of pathnames, got ~S." values)))
  (mapcar #'%canonical-permission-executable values))

(defclass <tool-permission> ()
  ((tool-id :initarg :tool-id
            :reader tool-permission-tool-id)
   (filesystem-read-roots :initarg :filesystem-read-roots
                          :initform '()
                          :reader tool-permission-filesystem-read-roots)
   (filesystem-write-roots :initarg :filesystem-write-roots
                           :initform '()
                           :reader tool-permission-filesystem-write-roots)
   (process-executables :initarg :process-executables
                        :initform '()
                        :reader tool-permission-process-executables)
   (process-working-directories :initarg :process-working-directories
                                :initform '()
                                :reader tool-permission-process-working-directories)
   (risk-level :initarg :risk-level
               :initform :low
               :reader tool-permission-risk-level)
   (requires-approval-p :initarg :requires-approval-p
                        :initform nil
                        :reader tool-permission-requires-approval-p))
  (:documentation "Explicit capability declaration for one tool id.

The declaration is separate from <TOOL-DEFINITION> metadata. All roots and
executables are canonicalized at construction. Empty capability lists deny the
corresponding filesystem/process capability. RISK-LEVEL :HIGH automatically
requires approval."))

(defun make-tool-permission (&key tool-id filesystem-read-roots filesystem-write-roots
                                  process-executables process-working-directories
                                  (risk-level :low) requires-approval-p)
  "Create and validate a <TOOL-PERMISSION> declaration for TOOL-ID.

Filesystem roots and process working directories must be existing absolute
directories. Process executables must be existing absolute file paths."
  (unless (and tool-id (symbolp tool-id))
    (%permission-invalid
     (format nil "Tool id must be a non-nil symbol, got ~S." tool-id)))
  (unless (member risk-level '(:low :medium :high) :test #'eq)
    (%permission-invalid
     (format nil "Risk level must be :LOW, :MEDIUM, or :HIGH, got ~S." risk-level)))
  (unless (member requires-approval-p '(t nil))
    (%permission-invalid
     (format nil ":REQUIRES-APPROVAL-P must be T or NIL, got ~S." requires-approval-p)))
  (make-instance '<tool-permission>
                 :tool-id tool-id
                 :filesystem-read-roots
                 (%canonical-permission-directories "Filesystem read"
                                                    filesystem-read-roots)
                 :filesystem-write-roots
                 (%canonical-permission-directories "Filesystem write"
                                                    filesystem-write-roots)
                 :process-executables
                 (%canonical-permission-executables process-executables)
                 :process-working-directories
                 (%canonical-permission-directories "Process working"
                                                    process-working-directories)
                 :risk-level risk-level
                 :requires-approval-p (or requires-approval-p
                                          (eq risk-level :high))))
