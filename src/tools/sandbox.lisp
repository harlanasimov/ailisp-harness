(in-package #:lisp-harness.tools)

(defun %sandbox-invalid-policy (reason)
  (error 'invalid-sandbox-policy :reason reason))

(defun %canonical-sandbox-root (value)
  (unless (or (stringp value) (pathnamep value))
    (%sandbox-invalid-policy
     (format nil "Sandbox root must be a string or pathname, got ~S." value)))
  (handler-case
      (let* ((pathname (uiop:ensure-directory-pathname value)))
        (unless (eq :absolute (first (pathname-directory pathname)))
          (%sandbox-invalid-policy
           (format nil "Sandbox root ~S must be absolute." value)))
        (let ((true (truename pathname)))
          (when (pathname-name true)
            (%sandbox-invalid-policy
             (format nil "Sandbox root ~S is not an existing directory." value)))
          (uiop:ensure-directory-pathname true)))
    (invalid-sandbox-policy (condition) (error condition))
    (error (condition)
      (%sandbox-invalid-policy
       (format nil "Invalid sandbox root ~S: ~A" value condition)))))

(defclass <sandbox-policy> ()
  ((mode :initarg :mode
         :initform :workspace-write
         :reader sandbox-policy-mode)
   (workspace-roots :initarg :workspace-roots
                    :initform '()
                    :reader %sandbox-policy-workspace-roots)
   (additional-roots :initarg :additional-roots
                     :initform '()
                     :reader %sandbox-policy-additional-roots)
   (allow-network-p :initarg :allow-network-p
                    :initform nil
                    :reader sandbox-policy-allow-network-p))
  (:documentation "Per-call sandbox capability policy.

MODE is :READ-ONLY, :WORKSPACE-WRITE, or :DANGER-FULL-ACCESS. Workspace roots
are writable in :WORKSPACE-WRITE mode; additional roots are read-only. Both
root lists are readable in read-only/workspace-write modes."))

(defun make-sandbox-policy (&key (mode :workspace-write) workspace-roots
                                      additional-roots (allow-network-p nil))
  "Create a validated <SANDBOX-POLICY>."
  (unless (member mode '(:read-only :workspace-write :danger-full-access) :test #'eq)
    (%sandbox-invalid-policy
     (format nil "Sandbox mode must be :READ-ONLY, :WORKSPACE-WRITE, or :DANGER-FULL-ACCESS, got ~S."
             mode)))
  (unless (listp workspace-roots)
    (%sandbox-invalid-policy "Workspace roots must be a list."))
  (unless (listp additional-roots)
    (%sandbox-invalid-policy "Additional roots must be a list."))
  (unless (member allow-network-p '(t nil))
    (%sandbox-invalid-policy "Allow-network flag must be T or NIL."))
  (make-instance '<sandbox-policy>
                 :mode mode
                 :workspace-roots (mapcar #'%canonical-sandbox-root workspace-roots)
                 :additional-roots (mapcar #'%canonical-sandbox-root additional-roots)
                 :allow-network-p allow-network-p))

(defun sandbox-policy-workspace-roots (policy)
  "Return POLICY's workspace roots as a fresh list."
  (check-type policy <sandbox-policy>)
  (copy-list (%sandbox-policy-workspace-roots policy)))

(defun sandbox-policy-additional-roots (policy)
  "Return POLICY's additional read-only roots as a fresh list."
  (check-type policy <sandbox-policy>)
  (copy-list (%sandbox-policy-additional-roots policy)))

(defun sandbox-policy-summary (policy)
  "Return a deterministic serializable summary plist for POLICY."
  (check-type policy <sandbox-policy>)
  (list :mode (sandbox-policy-mode policy)
        :workspace-roots (mapcar #'namestring
                                 (%sandbox-policy-workspace-roots policy))
        :additional-roots (mapcar #'namestring
                                  (%sandbox-policy-additional-roots policy))
        :allow-network-p (sandbox-policy-allow-network-p policy)))

(defun %sandbox-path-under-root-p (path root)
  (let ((target-directory (pathname-directory (pathname path)))
        (root-directory (pathname-directory (pathname root))))
    (and (listp target-directory)
         (listp root-directory)
         (>= (length target-directory) (length root-directory))
         (equal (subseq target-directory 0 (length root-directory))
                root-directory))))

(defun %sandbox-path-under-any-p (path roots)
  (some (lambda (root) (%sandbox-path-under-root-p path root)) roots))

(defun sandbox-authorize-path (policy path mode &key tool-id)
  "Authorize canonical PATH for :READ or :WRITE under POLICY.

Signals SANDBOX-DENIED when policy forbids the operation."
  (check-type policy <sandbox-policy>)
  (check-type mode (member :read :write))
  (let ((policy-mode (sandbox-policy-mode policy)))
    (cond
      ((eq policy-mode :danger-full-access) path)
      ((and (eq mode :write) (eq policy-mode :read-only))
       (error 'sandbox-denied
              :tool-id tool-id
              :operation :filesystem-write
              :target path
              :mode policy-mode
              :reason "Sandbox policy :READ-ONLY forbids filesystem writes."))
      ((eq mode :read)
       (let ((roots (append (%sandbox-policy-workspace-roots policy)
                            (%sandbox-policy-additional-roots policy))))
         (if (%sandbox-path-under-any-p path roots)
             path
             (error 'sandbox-denied
                    :tool-id tool-id
                    :operation :filesystem-read
                    :target path
                    :mode policy-mode
                    :reason "Path is outside the sandbox read roots."))))
      (t
       (if (%sandbox-path-under-any-p path (%sandbox-policy-workspace-roots policy))
           path
           (error 'sandbox-denied
                  :tool-id tool-id
                  :operation :filesystem-write
                  :target path
                  :mode policy-mode
                  :reason "Path is outside the sandbox workspace-write roots."))))))

(defclass <sandbox-backend> ()
  ()
  (:documentation "Protocol base class for best-effort sandbox backends."))

(defun %normalize-sandbox-backend (backend)
  (unless (or (null backend) (typep backend '<sandbox-backend>))
    (error 'invalid-sandbox-backend
           :reason (format nil "Sandbox backend must be NIL or a <SANDBOX-BACKEND>, got ~S."
                           backend)))
  backend)

(defgeneric sandbox-backend-name (backend)
  (:documentation "Return a stable keyword/symbol name for BACKEND."))

(defgeneric sandbox-backend-available-p (backend)
  (:documentation "Return true when BACKEND can enforce its policy on this host."))

(defgeneric sandbox-backend-enforcement (backend)
  (:documentation "Return an enforcement plist (:LEVEL :MECHANISM ...)."))

(defgeneric sandbox-backend-wrap-command (backend policy program arguments directory)
  (:documentation "Return (values wrapped-program wrapped-arguments enforcement)
for running PROGRAM with ARGUMENTS in DIRECTORY under POLICY, or signal
SANDBOX-UNAVAILABLE when BACKEND cannot enforce policy."))

(defmethod sandbox-backend-wrap-command ((backend <sandbox-backend>) policy
                                        program arguments directory)
  (declare (ignore policy directory))
  (values program arguments (sandbox-backend-enforcement backend)))

(defun %sandbox-file-executable-p (path)
  (handler-case
      (let ((probe (probe-file path)))
        (and probe (pathname-name (truename probe)) t))
    (error () nil)))

(defclass <unavailable-sandbox-backend> (<sandbox-backend>)
  ((reason :initarg :reason
           :initform "Sandbox backend is unavailable on this host."
           :reader unavailable-sandbox-backend-reason))
  (:documentation "Fail-closed sandbox backend that can never enforce policy."))

(defun make-unavailable-sandbox-backend (&key (reason "Sandbox backend is unavailable on this host."))
  "Create an intentionally unavailable sandbox backend."
  (unless (stringp reason)
    (error 'invalid-sandbox-backend
           :reason "Unavailable backend reason must be a string."))
  (make-instance '<unavailable-sandbox-backend> :reason reason))

(defmethod sandbox-backend-name ((backend <unavailable-sandbox-backend>))
  (declare (ignore backend))
  :unavailable)

(defmethod sandbox-backend-available-p ((backend <unavailable-sandbox-backend>))
  (declare (ignore backend))
  nil)

(defmethod sandbox-backend-enforcement ((backend <unavailable-sandbox-backend>))
  (list :level :none
        :mechanism :unavailable
        :available-p nil
        :reason (unavailable-sandbox-backend-reason backend)))

(defmethod sandbox-backend-wrap-command ((backend <unavailable-sandbox-backend>)
                                        policy program arguments directory)
  (declare (ignore policy program arguments directory))
  (error 'sandbox-unavailable
         :backend-name (sandbox-backend-name backend)
         :reason (unavailable-sandbox-backend-reason backend)))

(defun %seatbelt-quote-path (path)
  (with-output-to-string (stream)
    (write-char #\" stream)
    (loop for character across (namestring path)
          do (when (member character '(#\\ #\"))
               (write-char #\\ stream))
             (write-char character stream))
    (write-char #\" stream)))

(defclass <macos-seatbelt-sandbox-backend> (<sandbox-backend>)
  ((executable :initarg :executable
               :initform "/usr/bin/sandbox-exec"
               :reader macos-seatbelt-sandbox-backend-executable))
  (:documentation "Best-effort macOS Seatbelt (sandbox-exec) backend."))

(defun make-macos-seatbelt-sandbox-backend
    (&key (executable "/usr/bin/sandbox-exec"))
  "Create a macOS Seatbelt sandbox backend using EXECUTABLE."
  (make-instance '<macos-seatbelt-sandbox-backend> :executable executable))

(defmethod sandbox-backend-name ((backend <macos-seatbelt-sandbox-backend>))
  (declare (ignore backend))
  :macos-seatbelt)

(defmethod sandbox-backend-available-p ((backend <macos-seatbelt-sandbox-backend>))
  (%sandbox-file-executable-p (macos-seatbelt-sandbox-backend-executable backend)))

(defmethod sandbox-backend-enforcement ((backend <macos-seatbelt-sandbox-backend>))
  (if (sandbox-backend-available-p backend)
      (list :level :full
            :mechanism :seatbelt
            :available-p t
            :executable (macos-seatbelt-sandbox-backend-executable backend))
      (list :level :none
            :mechanism :seatbelt
            :available-p nil
            :executable (macos-seatbelt-sandbox-backend-executable backend)
            :reason "sandbox-exec executable is not available.")))

(defun %seatbelt-profile (policy)
  (with-output-to-string (stream)
    (format stream "(version 1)~%(allow default)~%")
    (case (sandbox-policy-mode policy)
      (:read-only
       (format stream "(deny file-write*)~%")
       (format stream "(allow file-write* (literal \"/dev/null\"))~%"))
      (:workspace-write
       (format stream "(deny file-write*)~%")
       (format stream "(allow file-write* (literal \"/dev/null\"))~%")
       (dolist (root (%sandbox-policy-workspace-roots policy))
         (format stream "(allow file-write* (subpath ~A))~%"
                 (%seatbelt-quote-path root))))
      (:danger-full-access
       (format stream "(allow file-write*)~%")))))

(defmethod sandbox-backend-wrap-command ((backend <macos-seatbelt-sandbox-backend>)
                                        policy program arguments directory)
  (declare (ignore directory))
  (unless (sandbox-backend-available-p backend)
    (error 'sandbox-unavailable
           :backend-name (sandbox-backend-name backend)
           :reason "macOS sandbox-exec executable is not available."))
  (let ((profile (%seatbelt-profile policy)))
    (values (macos-seatbelt-sandbox-backend-executable backend)
            (append (list "-p" profile "--" program) arguments)
            (sandbox-backend-enforcement backend))))

(defclass <linux-bwrap-sandbox-backend> (<sandbox-backend>)
  ((executable :initarg :executable
               :initform "/usr/bin/bwrap"
               :reader linux-bwrap-sandbox-backend-executable))
  (:documentation "Best-effort Linux bubblewrap backend."))

(defun make-linux-bwrap-sandbox-backend (&key (executable "/usr/bin/bwrap"))
  "Create a Linux bubblewrap sandbox backend using EXECUTABLE."
  (make-instance '<linux-bwrap-sandbox-backend> :executable executable))

(defmethod sandbox-backend-name ((backend <linux-bwrap-sandbox-backend>))
  (declare (ignore backend))
  :linux-bwrap)

(defmethod sandbox-backend-available-p ((backend <linux-bwrap-sandbox-backend>))
  (%sandbox-file-executable-p (linux-bwrap-sandbox-backend-executable backend)))

(defmethod sandbox-backend-enforcement ((backend <linux-bwrap-sandbox-backend>))
  (if (sandbox-backend-available-p backend)
      (list :level :full
            :mechanism :bwrap
            :available-p t
            :executable (linux-bwrap-sandbox-backend-executable backend))
      (list :level :none
            :mechanism :bwrap
            :available-p nil
            :executable (linux-bwrap-sandbox-backend-executable backend)
            :reason "bwrap executable is not available.")))

(defmethod sandbox-backend-wrap-command ((backend <linux-bwrap-sandbox-backend>)
                                        policy program arguments directory)
  (unless (sandbox-backend-available-p backend)
    (error 'sandbox-unavailable
           :backend-name (sandbox-backend-name backend)
           :reason "bwrap executable is not available."))
  (let ((args (list "--ro-bind" "/" "/"
                    "--dev" "/dev"
                    "--proc" "/proc"
                    "--chdir" (namestring directory))))
    (dolist (root (%sandbox-policy-workspace-roots policy))
      (setf args (append args
                         (list "--bind" (namestring root) (namestring root)))))
    (dolist (root (%sandbox-policy-additional-roots policy))
      (setf args (append args
                         (list "--ro-bind" (namestring root) (namestring root)))))
    (setf args (append args (list "--" program) arguments))
    (values (linux-bwrap-sandbox-backend-executable backend)
            args
            (sandbox-backend-enforcement backend))))

(defclass <linux-landlock-sandbox-backend> (<sandbox-backend>)
  ((executable :initarg :executable
               :initform "/usr/bin/landlock-restrict"
               :reader linux-landlock-sandbox-backend-executable))
  (:documentation "Best-effort Linux Landlock helper backend.

Landlock requires an external helper executable because Common Lisp has no
portable Landlock binding; when the helper is missing the backend reports
unavailable and execution fails closed."))

(defun make-linux-landlock-sandbox-backend (&key (executable "/usr/bin/landlock-restrict"))
  "Create a Linux Landlock sandbox backend using EXECUTABLE."
  (make-instance '<linux-landlock-sandbox-backend> :executable executable))

(defmethod sandbox-backend-name ((backend <linux-landlock-sandbox-backend>))
  (declare (ignore backend))
  :linux-landlock)

(defmethod sandbox-backend-available-p ((backend <linux-landlock-sandbox-backend>))
  (%sandbox-file-executable-p (linux-landlock-sandbox-backend-executable backend)))

(defmethod sandbox-backend-enforcement ((backend <linux-landlock-sandbox-backend>))
  (if (sandbox-backend-available-p backend)
      (list :level :partial
            :mechanism :landlock
            :available-p t
            :executable (linux-landlock-sandbox-backend-executable backend))
      (list :level :none
            :mechanism :landlock
            :available-p nil
            :executable (linux-landlock-sandbox-backend-executable backend)
            :reason "Landlock helper executable is not available.")))

(defmethod sandbox-backend-wrap-command ((backend <linux-landlock-sandbox-backend>)
                                        policy program arguments directory)
  (declare (ignore policy directory))
  (unless (sandbox-backend-available-p backend)
    (error 'sandbox-unavailable
           :backend-name (sandbox-backend-name backend)
           :reason "Landlock helper executable is not available."))
  (values (linux-landlock-sandbox-backend-executable backend)
          (append (list "--" program) arguments)
          (sandbox-backend-enforcement backend)))

(defclass <windows-restricted-token-sandbox-backend> (<sandbox-backend>)
  ()
  (:documentation "Placeholder Windows restricted-token backend that fails closed when unavailable."))

(defun make-windows-restricted-token-sandbox-backend ()
  "Create a Windows restricted-token backend stub (currently unavailable)."
  (make-instance '<windows-restricted-token-sandbox-backend>))

(defmethod sandbox-backend-name ((backend <windows-restricted-token-sandbox-backend>))
  (declare (ignore backend))
  :windows-restricted-token)

(defmethod sandbox-backend-available-p ((backend <windows-restricted-token-sandbox-backend>))
  (declare (ignore backend))
  nil)

(defmethod sandbox-backend-enforcement ((backend <windows-restricted-token-sandbox-backend>))
  (declare (ignore backend))
  (list :level :none
        :mechanism :windows-restricted-token
        :available-p nil
        :reason "Windows restricted-token sandbox backend is not implemented on this host."))

(defun make-platform-sandbox-backend ()
  "Choose the best-effort sandbox backend for the current platform.

The chosen backend still reports availability explicitly and fails closed when
its mechanism is missing."
  (cond
    ((member :darwin *features*)
     (make-macos-seatbelt-sandbox-backend))
    ((member :linux *features*)
     (let ((bwrap (make-linux-bwrap-sandbox-backend)))
       (if (sandbox-backend-available-p bwrap)
           bwrap
           (make-linux-landlock-sandbox-backend))))
    ((member :windows *features*)
     (make-windows-restricted-token-sandbox-backend))
    (t
     (make-unavailable-sandbox-backend
      :reason "No sandbox backend is implemented for this platform."))))
