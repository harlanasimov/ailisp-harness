(in-package #:ailh-platform)

(defvar *runtime-adapter* nil
  "Dynamically bindable host runtime adapter used by platform and shared utilities.")

(defclass runtime-adapter ()
  ()
  (:documentation "Protocol for host runtime primitives that depend on the Lisp implementation or operating system."))

(defun current-runtime-adapter ()
  "Return the current dynamically bound runtime adapter."
  (or *runtime-adapter*
      (error 'platform-unavailable
             :operation :current-runtime-adapter
             :reason "No runtime adapter is installed.")))

(defun call-with-runtime-adapter (adapter function)
  "Invoke FUNCTION with ADAPTER bound as the current runtime adapter."
  (check-type adapter runtime-adapter)
  (check-type function function)
  (let ((*runtime-adapter* adapter))
    (funcall function)))

(defmacro with-runtime-adapter ((adapter) &body body)
  "Evaluate BODY with ADAPTER bound as the current runtime adapter."
  `(call-with-runtime-adapter ,adapter (lambda () ,@body)))

(defgeneric runtime-adapter-implementation-name (adapter)
  (:documentation "Return a keyword identifying ADAPTER's host runtime implementation."))

(defgeneric runtime-adapter-threading-supported-p (adapter)
  (:documentation "Return true when ADAPTER can execute concurrent threads."))

(defgeneric runtime-adapter-program-supported-p (adapter)
  (:documentation "Return true when ADAPTER can launch external programs."))

(defgeneric runtime-adapter-call-with-timeout (adapter timeout function)
  (:documentation "Call FUNCTION under a TIMEOUT-second deadline using ADAPTER, signaling PLATFORM-TIMEOUT on expiry."))

(defgeneric runtime-adapter-string-to-octets (adapter string)
  (:documentation "Encode STRING as UTF-8 octets using ADAPTER."))

(defgeneric runtime-adapter-octets-to-string (adapter octets)
  (:documentation "Decode UTF-8 OCTETS to a string using ADAPTER."))

(defgeneric runtime-adapter-getenv (adapter name)
  (:documentation "Return the value of environment variable NAME using ADAPTER, or NIL when unset."))

(defgeneric runtime-adapter-finite-float-p (adapter value)
  (:documentation "Return true when floating-point VALUE is neither NaN nor infinite using ADAPTER."))

(defgeneric runtime-adapter-command-line-arguments (adapter)
  (:documentation "Return ADAPTER's process command-line argument list."))

(defgeneric runtime-adapter-runtime-pathname (adapter)
  (:documentation "Return the running Lisp runtime executable pathname via ADAPTER, or NIL."))

(defgeneric runtime-adapter-core-pathname (adapter)
  (:documentation "Return the running Lisp core pathname via ADAPTER, or NIL."))

(defgeneric runtime-adapter-make-mutex (adapter name)
  (:documentation "Create a mutual-exclusion primitive named NAME using ADAPTER."))

(defgeneric runtime-adapter-call-with-mutex (adapter mutex function)
  (:documentation "Invoke FUNCTION while holding MUTEX using ADAPTER."))

(defgeneric runtime-adapter-make-thread (adapter function name)
  (:documentation "Start FUNCTION on a worker named NAME using ADAPTER and return a thread handle."))

(defgeneric runtime-adapter-join-thread (adapter thread timeout)
  (:documentation "Wait for THREAD using ADAPTER, optionally bounded by TIMEOUT seconds, and return its result."))

(defgeneric runtime-adapter-thread-alive-p (adapter thread)
  (:documentation "Return true while THREAD is alive using ADAPTER."))

(defgeneric runtime-adapter-run-program (adapter program arguments options)
  (:documentation "Launch PROGRAM with ARGUMENTS and plist OPTIONS using ADAPTER and return an opaque process handle."))

(defgeneric runtime-adapter-process-alive-p (adapter process)
  (:documentation "Return true while external PROCESS is alive using ADAPTER."))

(defgeneric runtime-adapter-process-pid (adapter process)
  (:documentation "Return external PROCESS's process id using ADAPTER."))

(defgeneric runtime-adapter-process-exit-code (adapter process)
  (:documentation "Return external PROCESS's exit code using ADAPTER."))

(defgeneric runtime-adapter-process-kill (adapter process signal)
  (:documentation "Send SIGNAL to external PROCESS using ADAPTER."))

(defgeneric runtime-adapter-process-wait (adapter process timeout)
  (:documentation "Wait up to TIMEOUT seconds for external PROCESS using ADAPTER."))

(defgeneric runtime-adapter-process-close (adapter process)
  (:documentation "Close external PROCESS's runtime resources using ADAPTER."))

(defgeneric runtime-adapter-process-input (adapter process)
  (:documentation "Return external PROCESS's input stream using ADAPTER."))

(defgeneric runtime-adapter-process-output (adapter process)
  (:documentation "Return external PROCESS's output stream using ADAPTER."))

(defgeneric runtime-adapter-process-pty (adapter process)
  (:documentation "Return external PROCESS's PTY stream using ADAPTER."))

(defgeneric runtime-adapter-kill-pid (adapter pid signal)
  (:documentation "Send SIGNAL to PID using ADAPTER, returning true on success."))

(defgeneric runtime-adapter-pid-alive-p (adapter pid)
  (:documentation "Return true when PID can be signaled using ADAPTER."))

(defgeneric runtime-adapter-stream-file-descriptor (adapter stream)
  (:documentation "Return STREAM's operating-system file descriptor using ADAPTER, or NIL."))

(defgeneric runtime-adapter-wait-until-fd-usable (adapter fd direction timeout)
  (:documentation "Wait up to TIMEOUT seconds for FD to become usable in DIRECTION using ADAPTER."))

(defgeneric runtime-adapter-sync-stream (adapter stream)
  (:documentation "Flush STREAM to stable storage using ADAPTER."))

(defgeneric runtime-adapter-sync-file (adapter path)
  (:documentation "Flush the file at PATH to stable storage using ADAPTER."))

(defgeneric runtime-adapter-sync-directory (adapter path)
  (:documentation "Flush directory metadata at PATH to stable storage using ADAPTER."))

(defgeneric runtime-adapter-make-private-directory (adapter path)
  (:documentation "Create PATH as a private directory using ADAPTER."))

(defgeneric runtime-adapter-set-private-file-mode (adapter path)
  (:documentation "Restrict PATH to owner-only access using ADAPTER."))

(defgeneric runtime-adapter-remove-directory (adapter path)
  (:documentation "Remove an empty directory at PATH using ADAPTER."))

(defgeneric runtime-adapter-file-kind (adapter path)
  (:documentation "Return :DIRECTORY, :SYMLINK, :REGULAR, :OTHER, or NIL for PATH using ADAPTER."))

(defgeneric runtime-adapter-call-with-interrupt-handler (adapter signal handler function)
  (:documentation "Call FUNCTION with HANDLER installed for interrupt SIGNAL using ADAPTER."))

(defgeneric runtime-adapter-save-image (adapter path options)
  (:documentation "Save the current runtime image to PATH using ADAPTER and plist OPTIONS."))

(defun runtime-implementation-name ()
  "Return the current runtime adapter's implementation keyword."
  (runtime-adapter-implementation-name (current-runtime-adapter)))

(defun runtime-threading-supported-p ()
  "Return true when the current runtime adapter supports threads."
  (runtime-adapter-threading-supported-p (current-runtime-adapter)))

(defun host-program-supported-p ()
  "Return true when the current runtime adapter can launch external programs."
  (runtime-adapter-program-supported-p (current-runtime-adapter)))

(defun utf8-string-to-octets (string)
  "Encode STRING as UTF-8 octets."
  (runtime-adapter-string-to-octets (current-runtime-adapter) string))

(defun utf8-octets-to-string (octets)
  "Decode UTF-8 OCTETS to a string."
  (runtime-adapter-octets-to-string (current-runtime-adapter) octets))

(defun utf8-octet-length (string)
  "Return the UTF-8 encoded byte length of STRING."
  (length (utf8-string-to-octets string)))

(defun environment-variable (name)
  "Return the value of environment variable NAME, or NIL when unset."
  (check-type name string)
  (runtime-adapter-getenv (current-runtime-adapter) name))

(defun finite-real-number-p (value)
  "Return true when VALUE is a real number that is neither NaN nor infinite."
  (and (realp value)
       (or (not (floatp value))
           (runtime-adapter-finite-float-p (current-runtime-adapter) value))))

(defun command-line-arguments ()
  "Return the current process command-line argument list."
  (runtime-adapter-command-line-arguments (current-runtime-adapter)))

(defun runtime-executable-pathname ()
  "Return the running Lisp runtime executable pathname, or NIL when unavailable."
  (runtime-adapter-runtime-pathname (current-runtime-adapter)))

(defun runtime-core-pathname ()
  "Return the running Lisp core pathname, or NIL when unavailable."
  (runtime-adapter-core-pathname (current-runtime-adapter)))

(defun call-with-runtime-timeout (timeout function)
  "Call FUNCTION, enforcing TIMEOUT seconds when non-NIL, using the current runtime adapter."
  (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
    (invalid-platform-argument
     (format nil "Timeout must be NIL or a positive real, got ~S." timeout)))
  (check-type function function)
  (restart-case
      (runtime-adapter-call-with-timeout (current-runtime-adapter) timeout function)
    (:continue-without-timeout ()
      :report "Run the operation again without a timeout."
      (funcall function))))

(defun run-host-program (program arguments
                         &key wait search input output error directory environment
                           pty external-format)
  "Launch external PROGRAM with ARGUMENTS and return an opaque process handle.

The remaining keyword arguments mirror the underlying host process options."
  (runtime-adapter-run-program
   (current-runtime-adapter) program arguments
   (list :wait wait
         :search search
         :input input
         :output output
         :error error
         :directory directory
         :environment environment
         :pty pty
         :external-format external-format)))

(defun host-process-alive-p (process)
  "Return true while external PROCESS is alive."
  (runtime-adapter-process-alive-p (current-runtime-adapter) process))

(defun host-process-pid (process)
  "Return external PROCESS's process id."
  (runtime-adapter-process-pid (current-runtime-adapter) process))

(defun host-process-exit-code (process)
  "Return external PROCESS's exit code."
  (runtime-adapter-process-exit-code (current-runtime-adapter) process))

(defun host-process-kill (process signal)
  "Send SIGNAL (:TERM, :KILL, or :INT) to external PROCESS."
  (runtime-adapter-process-kill (current-runtime-adapter) process signal))

(defun host-process-wait (process timeout)
  "Wait up to TIMEOUT seconds for external PROCESS."
  (runtime-adapter-process-wait (current-runtime-adapter) process timeout))

(defun host-process-close (process)
  "Close external PROCESS's runtime resources."
  (runtime-adapter-process-close (current-runtime-adapter) process))

(defun host-process-input (process)
  "Return external PROCESS's input stream."
  (runtime-adapter-process-input (current-runtime-adapter) process))

(defun host-process-output (process)
  "Return external PROCESS's output stream."
  (runtime-adapter-process-output (current-runtime-adapter) process))

(defun host-process-pty (process)
  "Return external PROCESS's PTY stream."
  (runtime-adapter-process-pty (current-runtime-adapter) process))

(defun stream-file-descriptor (stream)
  "Return STREAM's operating-system file descriptor, or NIL when unavailable."
  (runtime-adapter-stream-file-descriptor (current-runtime-adapter) stream))

(defun wait-until-file-descriptor-usable (fd direction timeout)
  "Wait up to TIMEOUT seconds for FD to become usable in DIRECTION."
  (runtime-adapter-wait-until-fd-usable (current-runtime-adapter) fd direction timeout))

(defun call-with-interrupt-handler (signal handler function)
  "Call FUNCTION with HANDLER installed for interrupt SIGNAL when supported."
  (check-type function function)
  (runtime-adapter-call-with-interrupt-handler
   (current-runtime-adapter) signal handler function))

(defun save-runtime-image (path &key toplevel executable purify)
  "Save the current runtime image to PATH.

TOPLEVEL is the entry-point function for an executable image. EXECUTABLE and
PURIFY request executable image and heap purification behavior when supported."
  (runtime-adapter-save-image
   (current-runtime-adapter) path
   (list :toplevel toplevel
         :executable executable
         :purify purify)))
