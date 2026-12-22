(in-package #:ailh-platform)

(defvar *current-platform* nil
  "Dynamically bindable default platform used by convenience entry points.")

(defun current-platform ()
  "Return the current dynamically bound platform or the default native platform."
  (or *current-platform*
      (error 'platform-unavailable
             :operation :current-platform
             :reason "No current platform is installed.")))

(defclass clock ()
  ()
  (:documentation "Abstract monotonic/wall clock and sleeper."))

(defgeneric clock-now (clock)
  (:documentation "Return monotonic seconds for CLOCK."))

(defgeneric clock-wall-time (clock)
  (:documentation "Return CL-style universal time for CLOCK."))

(defgeneric clock-sleep (clock seconds)
  (:documentation "Wait SECONDS on CLOCK."))

(defclass platform ()
  ((clock :initarg :clock
          :reader platform-clock))
  (:documentation "Injectable collection of runtime primitives used by core modules."))

(defclass platform-lock () ()
  (:documentation "Abstract platform mutual-exclusion lock protocol object."))
(defclass platform-atomic () ()
  (:documentation "Abstract platform atomic cell protocol object."))
(defclass platform-thread () ()
  (:documentation "Abstract platform worker thread handle protocol object."))
(defgeneric platform-call-with-timeout (platform timeout function)
  (:documentation "Call FUNCTION, enforcing TIMEOUT seconds when non-NIL."))

(defgeneric platform-make-lock (platform &key name)
  (:documentation "Create a mutual-exclusion lock associated with PLATFORM."))

(defgeneric platform-make-atomic (platform &key initial-value)
  (:documentation "Create an atomic cell associated with PLATFORM."))

(defgeneric call-with-platform-lock (lock function)
  (:documentation "Invoke FUNCTION while holding LOCK."))

(defgeneric make-platform-scheduler (platform &key name)
  (:documentation "Create a worker scheduler associated with PLATFORM."))

(defgeneric platform-spawn (platform function &key name)
  (:documentation "Start FUNCTION as a worker on PLATFORM and return a thread handle."))

(defgeneric platform-join (platform thread &key timeout)
  (:documentation "Wait for THREAD on PLATFORM and return its result."))

(defgeneric platform-thread-alive (platform thread)
  (:documentation "Return true while THREAD is alive."))

(defgeneric platform-supports-threading-p (platform)
  (:documentation "Return true when PLATFORM can execute workers concurrently."))

(defgeneric platform-process-kill (platform pid signal)
  (:documentation "Send SIGNAL (:TERM, :KILL, or :INT) to PID."))

(defgeneric platform-process-alive-p (platform pid)
  (:documentation "Return true when PID exists and can be signaled."))

(defgeneric platform-sync-stream (platform stream)
  (:documentation "Flush STREAM to stable storage when supported."))

(defgeneric platform-sync-file (platform path)
  (:documentation "Flush a file at PATH to stable storage."))

(defgeneric platform-sync-directory (platform path)
  (:documentation "Flush directory metadata at PATH to stable storage."))

(defgeneric platform-make-private-directory (platform path)
  (:documentation "Create PATH as a private directory."))

(defgeneric platform-set-private-file-mode (platform path)
  (:documentation "Restrict PATH to owner-only access."))

(defgeneric platform-remove-directory (platform path)
  (:documentation "Remove an empty directory at PATH."))

(defgeneric platform-file-kind (platform path)
  (:documentation "Return :DIRECTORY, :SYMLINK, :REGULAR, :OTHER, or NIL for PATH."))

(defgeneric atomic-value (atomic)
  (:documentation "Return the current value of ATOMIC."))

(defgeneric (setf atomic-value) (value atomic)
  (:documentation "Set ATOMIC's value and return VALUE."))

(defgeneric atomic-swap (atomic new-value)
  (:documentation "Atomically replace ATOMIC's value and return the previous value."))

(defgeneric atomic-compare-and-swap (atomic expected new-value)
  (:documentation "Atomically replace ATOMIC with NEW-VALUE when equal to EXPECTED.

Returns the previous value and a boolean indicating success."))
