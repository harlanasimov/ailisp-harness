(in-package #:ailh-execution-core)

;;; Execution context protocol and bounded process mechanics

(defgeneric execution-context-context (context)
  (:documentation "Return the kernel CONTEXT associated with an execution context, or NIL."))
(defgeneric execution-context-scope (context)
  (:documentation "Return the Scope associated with an execution context, or NIL."))
(defgeneric execution-context-timeout (context)
  (:documentation "Return the effective timeout (seconds) for an execution context, or NIL."))
(defgeneric execution-context-cancellation-token (context)
  (:documentation "Return the cooperative cancellation token for an execution context, or NIL."))
(defgeneric execution-context-agent (context)
  (:documentation "Return the agent identifier associated with an execution context, or NIL."))
(defgeneric execution-context-definition (context)
  (:documentation "Return an opaque tool definition attached to an execution context, or NIL."))
(defgeneric execution-context-permission (context)
  (:documentation "Return an opaque permission object attached to an execution context, or NIL."))
(defgeneric execution-context-sandbox-policy (context)
  (:documentation "Return an opaque sandbox policy attached to an execution context, or NIL."))
(defgeneric execution-context-sandbox-backend (context)
  (:documentation "Return an opaque sandbox backend attached to an execution context, or NIL."))
(defgeneric execution-context-security-manager (context)
  (:documentation "Return the SECURITY-MANAGER attached to an execution context, or NIL."))
(defgeneric execution-context-security-decision (context)
  (:documentation "Return the POLICY-DECISION attached to an execution context, or NIL."))
(defgeneric execution-context-execution-service (context)
  (:documentation "Return the EXECUTION-SERVICE attached to an execution context, or NIL."))
(defgeneric execution-context-principal (context)
  (:documentation "Return the security principal associated with an execution context, or NIL."))
(defgeneric execution-context-capability-token (context)
  (:documentation "Return the capability token associated with an execution context, or NIL."))
(defgeneric execution-context-tool-id (context)
  (:documentation "Return the tool identifier associated with an execution context, or NIL."))
(defgeneric execution-context-cancellation-requested-p (context)
  (:documentation "Return true when the execution context requests cancellation."))
(defgeneric execution-context-prepare-process (context program arguments
                                               &key directory environment timeout
                                               max-output-bytes)
  (:documentation "Prepare a process invocation for CONTEXT and return a prepared-process plist.

Implementations may enforce authorization/sandbox boundaries owned by the
context provider; execution adapters themselves never evaluate authorization."))
(defgeneric execution-context-run-process (context program arguments
                                           &key directory environment timeout
                                           max-output-bytes)
  (:documentation "Execute a bounded process for CONTEXT and return an EXECUTION-PROCESS-RESULT."))
(defgeneric execution-context-resolve-path (context path mode)
  (:documentation "Resolve and validate PATH for MODE (:READ or :WRITE) within CONTEXT."))
(defgeneric execution-context-write-file (context path content &key if-exists)
  (:documentation "Write bounded CONTENT to PATH for CONTEXT."))
(defgeneric execution-execute-prepared-process (context prepared)
  (:documentation "Execute a prepared-process plist for CONTEXT and return an EXECUTION-PROCESS-RESULT."))

(defun %context-plist-value (context key)
  (and (listp context)
       (handler-case (progn (getf context key) t) (error () nil))
       (getf context key)))

(defmethod execution-context-context (context)
  (%context-plist-value context :context))
(defmethod execution-context-scope (context)
  (%context-plist-value context :scope))
(defmethod execution-context-timeout (context)
  (%context-plist-value context :timeout))
(defmethod execution-context-cancellation-token (context)
  (%context-plist-value context :cancellation-token))
(defmethod execution-context-agent (context)
  (%context-plist-value context :agent))
(defmethod execution-context-definition (context)
  (%context-plist-value context :definition))
(defmethod execution-context-permission (context)
  (%context-plist-value context :permission))
(defmethod execution-context-sandbox-policy (context)
  (%context-plist-value context :sandbox-policy))
(defmethod execution-context-sandbox-backend (context)
  (%context-plist-value context :sandbox-backend))
(defmethod execution-context-security-manager (context)
  (%context-plist-value context :security-manager))
(defmethod execution-context-security-decision (context)
  (%context-plist-value context :security-decision))
(defmethod execution-context-execution-service (context)
  (%context-plist-value context :execution-service))
(defmethod execution-context-principal (context)
  (%context-plist-value context :principal))
(defmethod execution-context-capability-token (context)
  (%context-plist-value context :capability-token))
(defmethod execution-context-tool-id (context)
  (%context-plist-value context :tool-id))

(defmethod execution-context-cancellation-requested-p (context)
  (let ((token (execution-context-cancellation-token context)))
    (cond
      ((null token) nil)
      ((typep token 'ailh-platform:cancellation-token)
       (and (cancellation-token-cancelled-p token) t))
      ((functionp token)
       (handler-case (not (null (funcall token))) (error () t)))
      (t nil))))

(defclass execution-process-result ()
  ((exit-code :initarg :exit-code
              :reader execution-process-result-exit-code)
   (stdout :initarg :stdout
           :initform ""
           :reader execution-process-result-stdout)
   (stderr :initarg :stderr
           :initform ""
           :reader execution-process-result-stderr)
   (stdout-truncated-p :initarg :stdout-truncated-p
                       :initform nil
                       :reader execution-process-result-stdout-truncated-p)
   (stderr-truncated-p :initarg :stderr-truncated-p
                       :initform nil
                       :reader execution-process-result-stderr-truncated-p))
  (:documentation "Bounded child-process result returned by the execution process boundary."))

(defun make-execution-process-result (&key exit-code (stdout "") (stderr "")
                                           stdout-truncated-p stderr-truncated-p)
  "Create an EXECUTION-PROCESS-RESULT."
  (make-instance 'execution-process-result
                 :exit-code exit-code
                 :stdout (or stdout "")
                 :stderr (or stderr "")
                 :stdout-truncated-p (and stdout-truncated-p t)
                 :stderr-truncated-p (and stderr-truncated-p t)))

(defun %execution-process-utf8-width (character)
  (let ((code (char-code character)))
    (cond ((< code 128) 1)
          ((< code 2048) 2)
          ((< code 65536) 3)
          (t 4))))

(defun %execution-truncate-utf8 (text max-bytes)
  (let ((text (or text "")))
    (if (or (null max-bytes) (not (integerp max-bytes)) (minusp max-bytes)
            (<= (loop for character across text
                      sum (%execution-process-utf8-width character))
                max-bytes))
        (values text nil)
        (with-output-to-string (out)
          (let ((used 0))
            (loop for character across text
                  for width = (%execution-process-utf8-width character)
                  do (if (> (+ used width) max-bytes)
                         (return)
                         (progn
                           (write-char character out)
                           (incf used)))))
          ))))

(defun %execution-read-utf8-file (path &key max-bytes)
  (handler-case
      (with-open-file (stream path :direction :input
                                   :element-type '(unsigned-byte 8))
        (let* ((total (or (file-length stream) 0))
               (limit (if max-bytes (min total max-bytes) total))
               (octets (make-array limit :element-type '(unsigned-byte 8)))
               (count (if (plusp limit) (read-sequence octets stream) 0)))
          (values
           (if (zerop count)
               ""
               (handler-case
                   (utf8-octets-to-string (subseq octets 0 count))
                 (error ()
                   (loop for length from count downto 0
                         do (handler-case
                                (return (if (zerop length)
                                            ""
                                            (utf8-octets-to-string
                                             (subseq octets 0 length))))
                              (error () nil))
                         finally (return "")))))
           (and max-bytes (> total max-bytes)))))
    (error () (values "" nil))))

(defun %execution-unique-temp-path (prefix)
  (loop for attempt from 0 below 1000
        for name = (format nil "ailisp-harness-exec-~A-~D-~D.tmp"
                           prefix (platform-universal-time) (random 1000000000))
        for path = (merge-pathnames name (uiop:temporary-directory))
        unless (probe-file path)
          return path
        finally (return (merge-pathnames name (uiop:temporary-directory)))))

(defun %execution-process-tree-pids (root-pid)
  (handler-case
      (let ((output (uiop:run-program (list "/bin/ps" "-A" "-o" "pid=,ppid=")
                                      :force-shell nil :output :string
                                      :ignore-error-status t))
            (children (make-hash-table :test #'eql))
            (result '())
            (queue '()))
        (dolist (line (uiop:split-string output :separator '(#\Newline)))
          (let* ((trimmed (string-trim '(#\Space #\Tab #\Return) line))
                 (tokens (remove "" (uiop:split-string trimmed
                                                       :separator '(#\Space #\Tab))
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

(defun execution-process-kill-tree (process)
  "Terminate PROCESS and its descendants when possible (best effort)."
  (when process
    (let ((root-pid (with-best-effort-value (nil)
                      (host-process-pid process))))
      (when root-pid
        (dolist (pid (reverse (%execution-process-tree-pids root-pid)))
          (with-cleanup-errors-ignored
            (platform-process-kill (current-platform) pid :term)))
        (with-cleanup-errors-ignored
          (host-process-kill process :term))
        (platform-sleep 0.05)
        (dolist (pid (reverse (%execution-process-tree-pids root-pid)))
          (with-cleanup-errors-ignored
            (platform-process-kill (current-platform) pid :kill)))
        (when (host-process-alive-p process)
          (with-cleanup-errors-ignored
            (host-process-kill process :kill)))
        (loop repeat 20
              while (host-process-alive-p process)
              do (platform-sleep 0.01)))))
  process)

(defun %execution-normalized-environment (environment)
  (let ((normalized (or environment (list (cons :lang "C")))))
    (unless (and (listp normalized)
                 (every (lambda (entry)
                          (and (consp entry)
                               (keywordp (car entry))
                               (stringp (cdr entry))
                               (not (position #\Null (cdr entry)))))
                        normalized))
      (error 'execution-core-error
             :reason "Process environment must be an alist of (KEYWORD . STRING) pairs."))
    normalized))

(defun execution-run-process (program arguments
                              &key directory environment timeout max-output-bytes
                                cancellation-token)
  "Run PROGRAM with bounded ARGUMENTS and return an EXECUTION-PROCESS-RESULT.

Signals EXECUTION-CANCELLED on cooperative cancellation and EXECUTION-TIMEOUT
when TIMEOUT elapses. No shell is invoked and output is bounded by
MAX-OUTPUT-BYTES. This is a mechanical primitive; callers are responsible for
authorization through the Execution Service."
  (unless (and (listp arguments)
               (every (lambda (argument)
                        (and (stringp argument)
                             (not (position #\Null argument))))
                      arguments))
    (error 'execution-core-error
           :reason "Process arguments must be a list of strings without NUL characters."))
  (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
    (error 'execution-core-error
           :reason "Process timeout must be NIL or a positive real."))
  (unless (or (null max-output-bytes)
              (and (integerp max-output-bytes) (plusp max-output-bytes)))
    (error 'execution-core-error
           :reason "Process max-output-bytes must be NIL or a positive integer."))
  (let ((environment (or environment (list (cons :lang "C")))))
    (%execution-normalized-environment environment))
  (unless (host-program-supported-p)
    (error 'execution-core-error
           :reason "Host child process execution is unavailable on this platform."))
  (let ((out-path (%execution-unique-temp-path "stdout"))
        (err-path (%execution-unique-temp-path "stderr"))
        (process nil)
        (started (platform-monotonic-seconds))
        (stdout "")
        (stderr "")
        (stdout-truncated-p nil)
        (stderr-truncated-p nil)
        (exit-code nil))
    (flet ((cancelled-p ()
             (and cancellation-token
                  (typep cancellation-token 'ailh-platform:cancellation-token)
                  (cancellation-token-cancelled-p cancellation-token))))
      (unwind-protect
           (handler-case
               (progn
                 (when (cancelled-p)
                   (error 'execution-cancelled
                          :reason (or (cancellation-token-reason cancellation-token)
                                      "Execution process was cancelled before launch.")))
                 (setf process
                       (run-host-program
                        (namestring program) arguments
                        :wait nil :search nil
                        :output out-path
                        :error err-path
                        :directory (and directory (namestring directory))
                        :environment (or environment (list (cons :lang "C")))))
                 (loop
                   (when (cancelled-p)
                     (execution-process-kill-tree process)
                     (error 'execution-cancelled
                            :reason (or (cancellation-token-reason cancellation-token)
                                        "Execution process was cancelled.")))
                   (when (and timeout
                              (> (- (platform-monotonic-seconds) started) timeout))
                     (execution-process-kill-tree process)
                     (error 'execution-timeout
                            :timeout timeout
                            :reason "Execution process exceeded its timeout."))
                   (unless (host-process-alive-p process)
                     (multiple-value-setq (stdout stdout-truncated-p)
                       (%execution-read-utf8-file out-path :max-bytes max-output-bytes))
                     (multiple-value-setq (stderr stderr-truncated-p)
                       (%execution-read-utf8-file err-path :max-bytes max-output-bytes))
                     (setf exit-code (or (host-process-exit-code process) -1))
                     (return))
                   (platform-sleep 0.01))
                 (make-execution-process-result :exit-code exit-code
                                                :stdout stdout
                                                :stderr stderr
                                                :stdout-truncated-p stdout-truncated-p
                                                :stderr-truncated-p stderr-truncated-p))
             (execution-cancelled (condition) (error condition))
             (execution-timeout (condition) (error condition))
             (error (condition)
               (when process
                 (execution-process-kill-tree process))
               (error 'execution-core-error
                      :reason (format nil "Failed to execute program ~S: ~A"
                                      program condition))))
        (when process
          (when (host-process-alive-p process)
            (execution-process-kill-tree process))
          (with-cleanup-errors-ignored (host-process-close process)))
        (when (probe-file out-path)
          (with-cleanup-errors-ignored (delete-file out-path)))
        (when (probe-file err-path)
          (with-cleanup-errors-ignored (delete-file err-path)))))))

(defmethod execution-context-prepare-process (context program arguments
                                              &key directory environment timeout
                                              max-output-bytes)
  (declare (ignore context))
  (unless (or (stringp program) (pathnamep program))
    (error 'execution-core-error
           :reason (format nil "Process program must be a string or pathname, got ~S."
                           program)))
  (let ((directory (and directory
                        (uiop:ensure-directory-pathname directory)))
        (environment (or environment (list (cons :lang "C")))))
    (%execution-normalized-environment environment)
    (unless (or (null directory) (uiop:directory-exists-p directory))
      (error 'execution-core-error
             :reason (format nil "Process working directory does not exist: ~S."
                             directory)))
    (list :program (namestring program)
          :arguments (copy-list arguments)
          :directory directory
          :environment environment
          :timeout timeout
          :max-output-bytes max-output-bytes)))

(defmethod execution-context-run-process (context program arguments
                                          &key directory environment timeout
                                          max-output-bytes)
  (execution-run-process program arguments
                         :directory directory
                         :environment environment
                         :timeout timeout
                         :max-output-bytes max-output-bytes
                         :cancellation-token (execution-context-cancellation-token context)))

(defmethod execution-execute-prepared-process (context prepared)
  (let ((cancellation-token (execution-context-cancellation-token context)))
    (execution-run-process (getf prepared :program)
                           (getf prepared :arguments)
                           :directory (getf prepared :directory)
                           :environment (getf prepared :environment)
                           :timeout (getf prepared :timeout)
                           :max-output-bytes (getf prepared :max-output-bytes)
                           :cancellation-token cancellation-token)))

(defmethod execution-context-resolve-path (context path mode)
  (declare (ignore context mode))
  (when (and (stringp path) (position #\Null path))
    (error 'execution-core-error
           :reason "Path must not contain NUL characters."))
  (handler-case
      (let ((candidate (uiop:ensure-pathname path :defaults (uiop:getcwd) :want-absolute t)))
        (let ((probe (probe-file candidate)))
          (if probe
              (truename probe)
              candidate)))
    (error (condition)
      (error 'execution-core-error
             :reason (format nil "Invalid path ~S: ~A" path condition)))))

(defmethod execution-context-write-file (context path content
                                         &key (if-exists :error))
  (declare (ignore context))
  (with-open-file (stream path
                          :direction :output
                          :external-format :utf-8
                          :if-exists if-exists
                          :if-does-not-exist :create)
    (write-string content stream))
  path)
