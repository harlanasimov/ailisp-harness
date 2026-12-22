(in-package #:lisp-harness.platform)

(setf *current-platform* *native-platform*)

(defun native-platform ()
  "Return the shared default native platform instance."
  *native-platform*)

(defmacro with-platform ((platform) &body body)
  "Evaluate BODY with PLATFORM bound as the current platform."
  `(let ((*current-platform* ,platform))
     ,@body))

(defun call-with-platform (platform function)
  "Invoke FUNCTION with PLATFORM dynamically bound as the current platform."
  (check-type platform <platform>)
  (check-type function function)
  (with-platform (platform)
    (funcall function)))

(defmacro with-platform-lock ((lock) &body body)
  "Evaluate BODY while holding LOCK."
  `(call-with-platform-lock ,lock (lambda () ,@body)))

(defmacro with-lock ((lock) &body body)
  "Evaluate BODY while holding LOCK."
  `(with-platform-lock (,lock) ,@body))

(defun make-lock (&key name (platform (current-platform)))
  "Create a mutual-exclusion lock on PLATFORM."
  (platform-make-lock platform :name name))

(defun make-atomic (&key initial-value (platform (current-platform)))
  "Create an atomic cell on PLATFORM."
  (platform-make-atomic platform :initial-value initial-value))

(defun make-scheduler (&key name (platform (current-platform)))
  "Create a worker scheduler on PLATFORM."
  (make-platform-scheduler platform :name (or name "platform-scheduler")))

(defun spawn-thread (function &key name (platform (current-platform)))
  "Start FUNCTION as a worker on the current platform and return its handle."
  (platform-spawn platform function :name name))

(defun join-thread (thread &key timeout (platform (current-platform)))
  "Wait for THREAD on the current platform and return its result."
  (platform-join platform thread :timeout timeout))

(defun thread-alive-p (thread &optional (platform (current-platform)))
  "Return true while THREAD is alive on PLATFORM."
  (platform-thread-alive platform thread))

(defun platform-threading-supported-p (&optional (platform (current-platform)))
  "Return true when PLATFORM supports real concurrent workers."
  (platform-supports-threading-p platform))
