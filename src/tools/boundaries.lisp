(in-package #:ailh-tools)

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

(defun %security-policy-denied (execution-context operation target reason decision)
  (error 'security-policy-denied
         :tool-id (%boundary-tool-id execution-context)
         :operation operation
         :target target
         :reason reason
         :decision decision))

(defun %active-security-manager (execution-context &optional override)
  (or override
      (tool-execution-context-security-manager execution-context)
      (let ((context (tool-execution-context-context execution-context)))
        (and context (context-security-manager context)))
      (error 'security-manager-missing)))

(defun authorize-tool-operation (execution-context action resource
                                 &key tool-id risk-level requires-approval-p
                                      metadata allow-require-approval-p security-manager)
  "Evaluate ACTION/RESOURCE through EXECUTION-CONTEXT's Security Manager.

Returns an allowed POLICY-DECISION. Signals SECURITY-POLICY-DENIED when the
decision is :DENY, or when approval is required and ALLOW-REQUIRE-APPROVAL-P is
false. Resource metadata is passed to policies as :METADATA.

This tool boundary is a caller of the security protocol, not an extension
point for identity/trust/governance logic; future RFC-0023/RFC-0024 layers
attach inside AILH-SECURITY's policy/governance/approval pipeline."
  (check-type execution-context tool-execution-context)
  (let* ((action-key (cond
                       ((keywordp action) action)
                       ((and (symbolp action) action) action)
                       ((and (stringp action) (plusp (length action)))
                        (intern (string-upcase (substitute #\- #\_ action)) :keyword))
                       (t
                        (%permission-denied execution-context :security resource
                                             (format nil "Security action must be a symbol or string, got ~S."
                                                     action)))))
         (permission (tool-execution-context-permission execution-context))
         (effective-tool-id (or tool-id (%boundary-tool-id execution-context)))
         (effective-risk (or risk-level
                             (and permission (tool-permission-risk-level permission))))
         (effective-approval (or requires-approval-p
                                 (and permission
                                      (tool-permission-requires-approval-p permission))))
         (manager (%active-security-manager execution-context security-manager))
         (request
           (make-security-request
            :action action-key
            :resource resource
            :context execution-context
            :tool-id effective-tool-id
            :permission permission
            :sandbox-policy (tool-execution-context-sandbox-policy execution-context)
            :risk-level effective-risk
            :requires-approval-p (and effective-approval t)
            :metadata metadata))
         (pipeline-service
           (security-pipeline-service-for-context
            (tool-execution-context-context execution-context)
            :security-manager manager))
         (pipeline
           (security-pipeline-service-make-pipeline
            pipeline-service :approval-policy :defer))
         (result (authorize-security-request pipeline request))
         (decision (security-decision-result-decision result)))
    (cond
      ((policy-decision-denied-p decision)
       (%security-policy-denied
        execution-context action-key resource
        (or (policy-decision-reason decision)
            "Security policy denied the operation.")
        decision))
      ((and (policy-decision-approval-required-p decision)
            (not allow-require-approval-p))
       (%security-policy-denied
        execution-context action-key resource
        (or (policy-decision-reason decision)
            "Security policy requires approval for the operation.")
        decision))
      ((not (or (policy-decision-allowed-p decision)
                (and allow-require-approval-p
                     (policy-decision-approval-required-p decision))))
       (%security-policy-denied
        execution-context action-key resource
        (or (policy-decision-reason decision)
            "Security policy did not allow the operation.")
        decision))
      (t decision))))

(defun %positive-real-constraint (decision keys)
  (loop for key in keys
        for value = (policy-decision-constraint decision key)
        when (and (realp value) (plusp value))
          return value))

(defun %positive-integer-constraint (decision keys)
  (loop for key in keys
        for value = (policy-decision-constraint decision key)
        when (and (integerp value) (plusp value))
          return value))

(defun %apply-timeout-constraint (decision timeout)
  (let ((constraint (%positive-real-constraint
                     decision '(:timeout :timeout-seconds :max-timeout))))
    (cond
      ((null constraint) timeout)
      ((null timeout) constraint)
      (t (min timeout constraint)))))

(defun %apply-output-constraint (decision max-output-bytes)
  (let ((constraint (%positive-integer-constraint
                     decision '(:max-output-bytes :output-limit-bytes))))
    (cond
      ((null constraint) max-output-bytes)
      ((null max-output-bytes) constraint)
      (t (min max-output-bytes constraint)))))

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
  (check-type execution-context tool-execution-context)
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
      (authorize-tool-operation
       execution-context operation canonical-target
       :tool-id (%boundary-tool-id execution-context)
       :metadata (list :path (namestring canonical-target)
                       :mode mode))
      (let ((sandbox-policy (tool-execution-context-sandbox-policy execution-context)))
        (when sandbox-policy
          (sandbox-authorize-path sandbox-policy canonical-target mode
                                  :tool-id (%boundary-tool-id execution-context))))
      canonical-target)))

(defun read-tool-file (execution-context path)
  "Read and return the UTF-8 text content of PATH if permitted for read access."

  (check-type execution-context tool-execution-context)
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
  (check-type execution-context tool-execution-context)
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

(defclass tool-process-result ()
  ((exit-code :initarg :exit-code
              :reader tool-process-result-exit-code)
   (stdout :initarg :stdout
           :initform ""
           :reader tool-process-result-stdout)
   (stderr :initarg :stderr
           :initform ""
           :reader tool-process-result-stderr)
   (stdout-truncated-p :initarg :stdout-truncated-p
                       :initform nil
                       :reader tool-process-result-stdout-truncated-p)
   (stderr-truncated-p :initarg :stderr-truncated-p
                       :initform nil
                       :reader tool-process-result-stderr-truncated-p))
  (:documentation "Result of a permitted child process execution."))

(defun %utf8-char-width (character)
  (let ((code (char-code character)))
    (cond ((< code 128) 1)
          ((< code 2048) 2)
          ((< code 65536) 3)
          (t 4))))

(defun %truncate-utf8-string (text max-bytes)
  "Return (values prefix truncated-p) bounded by MAX-BYTES of UTF-8."
  (if (or (null max-bytes) (not (integerp max-bytes)) (minusp max-bytes)
          (<= (loop for ch across text sum (%utf8-char-width ch)) max-bytes))
      (values text nil)
      (with-output-to-string (out)
        (let ((used 0))
          (loop for ch across text
                for width = (%utf8-char-width ch)
                do (if (> (+ used width) max-bytes)
                       (return)
                       (progn
                         (write-char ch out)
                         (incf used))))
          (values (get-output-stream-string out) t)))))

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

(defun %decode-utf8-octets-prefix (octets count)
  (loop for length from count downto 0
        do (handler-case
               (return (if (zerop length)
                           ""
                           (ailh-platform:utf8-octets-to-string
                            (subseq octets 0 length))))
             (error () nil))
        finally (return "")))

(defun %read-file-utf8 (path &key max-bytes)
  (handler-case
      (with-open-file (stream path :direction :input
                                   :element-type '(unsigned-byte 8))
        (let* ((total (or (file-length stream) 0))
               (limit (if max-bytes (min total max-bytes) total))
               (octets (make-array limit :element-type '(unsigned-byte 8)))
               (count (if (plusp limit) (read-sequence octets stream) 0)))
          (values (if (zerop count)
                      ""
                      (handler-case
                          (ailh-platform:utf8-octets-to-string
                           (subseq octets 0 count))
                        (error () (%decode-utf8-octets-prefix octets count))))
                  (and max-bytes (> total max-bytes)))))
    (error () (values "" nil))))

(defun %unique-process-temp-path (prefix)
  (loop for attempt from 0 below 1000
        for name = (format nil "ailisp-harness-tool-~A-~D-~D.tmp"
                           prefix (platform-universal-time) (random 1000000000))
        for path = (merge-pathnames name (uiop:temporary-directory))
        unless (probe-file path)
          return path
        finally (return (merge-pathnames name (uiop:temporary-directory)))))

(defun %process-tree-pids (root-pid)
  (handler-case
      (let ((output (uiop:run-program (list "/bin/ps" "-A" "-o" "pid=,ppid=")
                                      :force-shell nil :output :string
                                      :ignore-error-status t))
            (children (make-hash-table :test #'eql))
            (result '())
            (queue '()))
        (dolist (line (uiop:split-string output :separator '(#\Newline)))
          (let* ((trimmed (string-trim '(#\Space #\Tab #\Return) line))
                 (tokens (remove "" (uiop:split-string trimmed :separator '(#\Space #\Tab))
                                 :test #'string=)))
            (when (>= (length tokens) 2)
              (let ((child (parse-integer (first tokens) :junk-allowed t))
                    (parent (parse-integer (second tokens) :junk-allowed t)))
                (when (and child parent)
                  (push child (gethash parent children)))))))
        (setf queue (copy-list (gethash root-pid children)))
        (loop while queue
              for pid = (pop queue)
              do (push pid result)
                 (dolist (child (gethash pid children))
                   (setf queue (append queue (list child)))))
        (nreverse result))
    (error () nil)))

(defun %kill-process-tree (process)
  (let ((root-pid (ailh-kernel:with-best-effort-value (nil)
       (ailh-platform:host-process-pid process))))
    (when root-pid
      (dolist (pid (reverse (%process-tree-pids root-pid)))
        (ailh-kernel:with-cleanup-errors-ignored
       (platform-process-kill (current-platform) pid :term)))
      (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-kill process :term))
      (platform-sleep 0.05)
      (dolist (pid (reverse (%process-tree-pids root-pid)))
        (ailh-kernel:with-cleanup-errors-ignored
       (platform-process-kill (current-platform) pid :kill)))
      (when (ailh-platform:host-process-alive-p process)
        (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-kill process :kill)))
      (loop repeat 20
            while (ailh-platform:host-process-alive-p process)
            do (platform-sleep 0.01))))
  process)

(defun %run-program-sbcl (execution-context program arguments directory
                          normalized-environment timeout max-output-bytes
                          &key process-tracker)
  (let ((out-path (%unique-process-temp-path "stdout"))
        (err-path (%unique-process-temp-path "stderr"))
        (process nil)
        (stdout "")
        (stderr "")
        (stdout-truncated-p nil)
        (stderr-truncated-p nil)
        (exit-code nil)
        (start (platform-now)))
    (unwind-protect
         (handler-case
             (progn
               (when (tool-execution-cancelled-p execution-context)
                 (error 'tool-execution-cancelled
                        :tool-id (%boundary-tool-id execution-context)
                        :reason "Tool execution was cancelled before process launch."))
               (setf process
                     (ailh-platform:run-host-program
                      program arguments
                      :wait nil
                      :search nil
                      :output out-path
                      :error err-path
                      :directory (namestring directory)
                      :environment normalized-environment))
               (when process-tracker
                 (funcall process-tracker process))
               (loop
                 (when (tool-execution-cancelled-p execution-context)
                   (%kill-process-tree process)
                   (error 'tool-execution-cancelled
                          :tool-id (%boundary-tool-id execution-context)
                          :reason "Tool process execution was cancelled."))
                 (when (and timeout
                            (> (- (platform-now) start) timeout))
                   (%kill-process-tree process)
                   (error 'tool-timeout-error
                          :tool-id (%boundary-tool-id execution-context)
                          :timeout timeout
                          :reason "Tool process execution exceeded its timeout."))
                 (unless (ailh-platform:host-process-alive-p process)
                   (multiple-value-setq (stdout stdout-truncated-p)
                     (%read-file-utf8 out-path :max-bytes max-output-bytes))
                   (multiple-value-setq (stderr stderr-truncated-p)
                     (%read-file-utf8 err-path :max-bytes max-output-bytes))
                   (setf exit-code (or (ailh-platform:host-process-exit-code process) -1))
                   (return))
                 (platform-sleep 0.01))
               (make-instance 'tool-process-result
                              :exit-code exit-code
                              :stdout stdout
                              :stderr stderr
                              :stdout-truncated-p stdout-truncated-p
                              :stderr-truncated-p stderr-truncated-p))
           (tool-execution-cancelled (condition) (error condition))
           (tool-timeout-error (condition) (error condition))
           (tool-process-error (condition) (error condition))
           (error (condition)
             (when process
               (%kill-process-tree process))
             (%process-error execution-context
                             (format nil "Failed to execute program ~S: ~A"
                                     program condition))))
      (when process
        (when (ailh-platform:host-process-alive-p process)
          (%kill-process-tree process))
        (ailh-kernel:with-cleanup-errors-ignored
       (ailh-platform:host-process-close process)))
      (when process-tracker
        (ailh-kernel:with-cleanup-errors-ignored
         (funcall process-tracker nil)))
      (when (probe-file out-path) (ailh-kernel:with-cleanup-errors-ignored
       (delete-file out-path)))
      (when (probe-file err-path) (ailh-kernel:with-cleanup-errors-ignored
       (delete-file err-path))))))

(defun prepare-tool-process (execution-context program arguments
                             &key directory environment timeout max-output-bytes)
  "Validate and prepare an allowlisted process invocation under the active policy.

Returns a plist (:PROGRAM :ARGUMENTS :DIRECTORY :ENVIRONMENT :TIMEOUT
:MAX-OUTPUT-BYTES :PERMISSION). PROGRAM must be an absolute executable allowed
by the active permission's PROCESS-EXECUTABLES; DIRECTORY must be an allowed
PROCESS-WORKING-DIRECTORY; ARGUMENTS must be strings without NUL. The active
sandbox policy/backend wraps the effective program and arguments here and
fails closed when no backend can enforce the policy."
  (check-type execution-context tool-execution-context)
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
                (%normalize-process-environment execution-context environment))
              (sandbox-policy (tool-execution-context-sandbox-policy execution-context))
              (sandbox-backend (tool-execution-context-sandbox-backend execution-context))
              (effective-timeout (or timeout
                                     (tool-execution-context-timeout execution-context)))
              (effective-max-output-bytes max-output-bytes)
              (effective-program (namestring true-program))
              (effective-arguments (copy-list arguments))
              (security-decision nil))
          (when (and effective-timeout
                     (not (and (realp effective-timeout) (plusp effective-timeout))))
            (error 'invalid-tool-pipeline
                   :reason (format nil "Process timeout must be NIL or a positive real, got ~S."
                                   effective-timeout)))
          (unless (or (null max-output-bytes)
                      (and (integerp max-output-bytes) (plusp max-output-bytes)))
            (error 'invalid-tool-pipeline
                   :reason (format nil "Process max-output-bytes must be NIL or a positive integer, got ~S."
                                   max-output-bytes)))
          (when sandbox-policy
            (unless (eq (sandbox-policy-mode sandbox-policy) :danger-full-access)
              (sandbox-authorize-path sandbox-policy true-directory :read
                                      :tool-id (%boundary-tool-id execution-context))
              (unless (and sandbox-backend
                           (sandbox-backend-available-p sandbox-backend))
                (error 'sandbox-unavailable
                       :backend-name (and sandbox-backend
                                          (sandbox-backend-name sandbox-backend))
                       :reason "A sandbox policy is active but no available sandbox backend can enforce it."))
              (multiple-value-setq (effective-program effective-arguments)
                (sandbox-backend-wrap-command
                 sandbox-backend sandbox-policy
                 (namestring true-program) arguments true-directory))))
          (setf security-decision
                (authorize-tool-operation
                 execution-context :process-execute program
                 :tool-id (%boundary-tool-id execution-context)
                 :metadata (list :program effective-program
                                 :directory (namestring true-directory)
                                 :sandbox-policy sandbox-policy)))
          (setf effective-timeout
                (%apply-timeout-constraint security-decision effective-timeout)
                effective-max-output-bytes
                (%apply-output-constraint security-decision effective-max-output-bytes))
          (list :program effective-program
                :arguments effective-arguments
                :directory true-directory
                :environment normalized-environment
                :timeout effective-timeout
                :max-output-bytes effective-max-output-bytes
                :permission permission
                :security-decision security-decision))))))

(defun %execute-prepared-tool-process (execution-context prepared
                                       &key process-tracker)
  "Execute an already validated/prepared process invocation and return TOOL-PROCESS-RESULT."
  (let ((effective-program (getf prepared :program))
        (effective-arguments (getf prepared :arguments))
        (true-directory (getf prepared :directory))
        (normalized-environment (getf prepared :environment))
        (effective-timeout (getf prepared :timeout))
        (effective-max-output (getf prepared :max-output-bytes)))
    (if (ailh-platform:host-program-supported-p)
        (%run-program-sbcl execution-context effective-program
                           effective-arguments true-directory
                           normalized-environment effective-timeout
                           effective-max-output
                           :process-tracker process-tracker)
        (handler-case
            (multiple-value-bind (stdout stderr exit-code)
                (uiop:run-program (cons effective-program effective-arguments)
                                  :force-shell nil
                                  :output :string
                                  :error-output :string
                                  :ignore-error-status t
                                  :directory true-directory
                                  :env normalized-environment)
              (multiple-value-bind (bounded-stdout stdout-truncated)
                  (%truncate-utf8-string (or stdout "") effective-max-output)
                (multiple-value-bind (bounded-stderr stderr-truncated)
                    (%truncate-utf8-string (or stderr "") effective-max-output)
                  (make-instance 'tool-process-result
                                 :exit-code exit-code
                                 :stdout bounded-stdout
                                 :stderr bounded-stderr
                                 :stdout-truncated-p stdout-truncated
                                 :stderr-truncated-p stderr-truncated))))
          (error (condition)
            (%process-error execution-context
                            (format nil "Failed to execute program ~S: ~A"
                                    effective-program condition)))))))

(defun %local-process-backend-handler (backend request &optional process-tracker)
  (declare (ignore backend))
  (let* ((parameters (execution-request-parameters request))
         (execution-context (getf parameters :execution-context))
         (prepared (getf parameters :prepared))
         (started (platform-monotonic-seconds))
         (result (%execute-prepared-tool-process execution-context prepared
                                                 :process-tracker process-tracker))
         (completed (platform-monotonic-seconds))
         (duration (max 0 (- completed started)))
         (stdout (tool-process-result-stdout result))
         (stderr (tool-process-result-stderr result)))
    (make-execution-result
     :execution-id (execution-request-id request)
     :backend-id :local-process
     :status :completed
     :exit-code (tool-process-result-exit-code result)
     :stdout stdout
     :stderr stderr
     :stdout-truncated-p (tool-process-result-stdout-truncated-p result)
     :stderr-truncated-p (tool-process-result-stderr-truncated-p result)
     :started-at started
     :completed-at completed
     :duration duration
     :resource-usage (list :wall-clock-time duration
                           :process-count 1
                           :output-bytes (+ (length stdout) (length stderr)))
     :value result)))

(defun make-local-process-execution-backend (&key (id :local-process)
                                                   (name "Local process execution backend"))
  "Create the unified execution backend that runs allowlisted child processes."
  (let ((active-processes (make-hash-table :test #'equal))
        (lock (make-lock :name "local-process-backend-active")))
    (flet ((record-process (execution-id process)
             (with-lock (lock)
               (if process
                   (setf (gethash execution-id active-processes) process)
                   (remhash execution-id active-processes))))
           (kill-active-process (execution-id)
             (let ((process (with-lock (lock)
                              (gethash execution-id active-processes))))
               (when process
                 (ailh-kernel:with-cleanup-errors-ignored
                   (%kill-process-tree process)))
               process)))
      (make-function-execution-backend
       :id id
       :name name
       :operations '(:process)
       :handler (lambda (backend request)
                  (%local-process-backend-handler
                   backend request
                   (let ((execution-id (execution-request-id request)))
                     (lambda (process)
                       (record-process execution-id process)))))
       :cancel-function (lambda (backend execution-id &key reason)
                          (declare (ignore backend reason))
                          (not (null (kill-active-process execution-id))))
       :terminate-function (lambda (backend execution-id &key reason)
                             (declare (ignore backend reason))
                             (not (null (kill-active-process execution-id))))
       :cleanup-function (lambda (backend execution-id)
                           (declare (ignore backend))
                           (kill-active-process execution-id)
                           t)
       :capabilities (list :operations '(:process)
                           :isolation-level :l3
                           :sandbox-aware-p t)
       :configuration (list :kind :local-process)))))

(defun make-local-process-execution-service
    (&key (name "local-process-execution-service")
          (security-manager nil)
          (default-profile (make-default-execution-profile)))
  "Create a fresh EXECUTION-SERVICE with a local-process backend.

SECURITY-MANAGER is required by the execution service; omitting it signals
SECURITY-MANAGER-MISSING."
  (let ((service (make-execution-service
                  :name name
                  :default-profile default-profile
                  :security-manager security-manager)))
    (execution-service-register-backend service
                                        (make-local-process-execution-backend))
    service))

(defun run-tool-process (execution-context program arguments
                         &key directory environment timeout max-output-bytes)
  "Run an allowlisted executable through the unified execution backend protocol.

PROGRAM must be an absolute executable path allowed by the active permission's
PROCESS-EXECUTABLES. ARGUMENTS must be a list of strings; no shell is invoked.
DIRECTORY is required and must be an allowed PROCESS-WORKING-DIRECTORY.
ENVIRONMENT is an optional alist of (KEYWORD . STRING); when omitted a minimal
clean environment containing only LANG=C is used and the parent environment is
never inherited. Returns a TOOL-PROCESS-RESULT after security policy
evaluation and execution through the local process backend."
  (check-type execution-context tool-execution-context)
  (let* ((prepared (prepare-tool-process execution-context program arguments
                                         :directory directory
                                         :environment environment
                                         :timeout timeout
                                         :max-output-bytes max-output-bytes))
         (service (or (tool-execution-context-execution-service execution-context)
                      (make-local-process-execution-service
                       :security-manager (%active-security-manager execution-context))))
         (decision (getf prepared :security-decision))
         (request (make-execution-request
                   :operation :process
                   :parameters (list :prepared prepared
                                     :execution-context execution-context)
                   :context (tool-execution-context-context execution-context)
                   :tool-id (%boundary-tool-id execution-context)
                   :timeout (getf prepared :timeout)
                   :resource-limits
                   (let ((limit (getf prepared :max-output-bytes)))
                     (when limit (list :max-output-bytes limit)))
                   :metadata (list :security-action :process-execute
                                   :security-resource program
                                   :permission (tool-execution-context-permission
                                                execution-context)
                                   :sandbox-policy
                                   (tool-execution-context-sandbox-policy
                                    execution-context))
                   :security-decision decision))
         (result (execute-with-service service request)))
    (case (execution-result-status result)
      (:timed-out
       (error 'tool-timeout-error
              :tool-id (%boundary-tool-id execution-context)
              :timeout (getf prepared :timeout)
              :reason (or (execution-result-error-message result)
                          "Tool process execution exceeded its timeout.")))
      (:cancelled
       (error 'tool-execution-cancelled
              :tool-id (%boundary-tool-id execution-context)
              :reason (or (execution-result-error-message result)
                          "Tool process execution was cancelled."))))
    (make-instance 'tool-process-result
                   :exit-code (or (execution-result-exit-code result) -1)
                   :stdout (or (execution-result-stdout result) "")
                   :stderr (or (execution-result-stderr result) "")
                   :stdout-truncated-p
                   (execution-result-stdout-truncated-p result)
                   :stderr-truncated-p
                   (execution-result-stderr-truncated-p result))))

(defun terminate-tool-process (process)
  "Terminate PROCESS and its descendants when possible (best effort)."
  (when process
    (%kill-process-tree process))
  process)

;;; Execution boundary protocol methods

(defmethod ailh-execution-core:execution-process-result-exit-code
    ((result tool-process-result))
  (tool-process-result-exit-code result))

(defmethod ailh-execution-core:execution-process-result-stdout
    ((result tool-process-result))
  (tool-process-result-stdout result))

(defmethod ailh-execution-core:execution-process-result-stderr
    ((result tool-process-result))
  (tool-process-result-stderr result))

(defmethod ailh-execution-core:execution-process-result-stdout-truncated-p
    ((result tool-process-result))
  (tool-process-result-stdout-truncated-p result))

(defmethod ailh-execution-core:execution-process-result-stderr-truncated-p
    ((result tool-process-result))
  (tool-process-result-stderr-truncated-p result))

(defmethod ailh-execution-core:execution-context-prepare-process
    ((execution-context tool-execution-context) program arguments
     &key directory environment timeout max-output-bytes)
  (prepare-tool-process execution-context program arguments
                        :directory directory
                        :environment environment
                        :timeout timeout
                        :max-output-bytes max-output-bytes))

(defmethod ailh-execution-core:execution-context-run-process
    ((execution-context tool-execution-context) program arguments
     &key directory environment timeout max-output-bytes)
  (run-tool-process execution-context program arguments
                    :directory directory
                    :environment environment
                    :timeout timeout
                    :max-output-bytes max-output-bytes))

(defmethod ailh-execution-core:execution-context-resolve-path
    ((execution-context tool-execution-context) path mode)
  (authorize-tool-path execution-context path mode))

(defmethod ailh-execution-core:execution-context-write-file
    ((execution-context tool-execution-context) path content
     &key (if-exists :error))
  (write-tool-file execution-context path content :if-exists if-exists))

(defmethod ailh-execution-core:execution-execute-prepared-process
    ((execution-context tool-execution-context) prepared)
  (%execute-prepared-tool-process execution-context prepared))
